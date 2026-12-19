import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sitepulse_data/logging/app_logger.dart';

/// JSON-file-backed preference store for mobile and desktop (`dart:io`) builds.
class IoPlatformPreferencesStore {
  final File file;
  Map<String, String>? _cache;

  IoPlatformPreferencesStore({
    Directory? directory,
    String fileName = 'sitepulse_preferences.json',
  }) : file = File(
         '${(directory ?? resolveDefaultDirectory()).path}'
         '${Platform.pathSeparator}$fileName',
       );

  static bool get isFlutterTest =>
      Platform.environment['FLUTTER_TEST'] == 'true';

  /// Resolves a writable per-user or per-test directory without external plugins.
  static Directory resolveDefaultDirectory() {
    if (isFlutterTest) {
      return Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}sitepulse_test_$pid',
      );
    }
    if (Platform.isWindows) {
      final appData =
          Platform.environment['APPDATA'] ??
          Platform.environment['LOCALAPPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return Directory('$appData${Platform.pathSeparator}SitePulse');
      }
    }
    final xdgConfig = Platform.environment['XDG_CONFIG_HOME'];
    if (xdgConfig != null && xdgConfig.isNotEmpty) {
      return Directory('$xdgConfig${Platform.pathSeparator}sitepulse');
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty && home != '/') {
      return Directory('$home${Platform.pathSeparator}.sitepulse');
    }
    return Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}sitepulse',
    );
  }

  Map<String, String> _ensureLoaded() {
    final cached = _cache;
    if (cached != null) return cached;
    final loaded = <String, String>{};
    try {
      if (file.existsSync()) {
        final raw = file.readAsStringSync();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              final k = entry.key?.toString();
              final v = entry.value;
              if (k != null && v is String) {
                loaded[k] = v;
              }
            }
          }
        }
      }
    } catch (error) {
      AppLogger.warn(
        'Failed to read persisted preferences; starting with empty store',
        tag: 'PlatformEnv',
        context: {'path': file.path, 'error': error.toString()},
      );
    }
    _cache = loaded;
    return loaded;
  }

  String? read(String key) => _ensureLoaded()[key];

  void write(String key, String? value) {
    final store = _ensureLoaded();
    if (value == null) {
      store.remove(key);
    } else {
      store[key] = value;
    }
    _persist(store);
  }

  /// Drops the in-memory cache so the next read re-hydrates from disk.
  void resetCache() {
    _cache = null;
  }

  void _persist(Map<String, String> store) {
    try {
      if (store.isEmpty) {
        if (file.existsSync()) {
          file.deleteSync();
        }
        return;
      }
      file.parent.createSync(recursive: true);
      final encoded = jsonEncode(store);
      final tmp = File('${file.path}.tmp.$pid');
      try {
        tmp.writeAsStringSync(encoded, flush: true);
        tmp.renameSync(file.path);
      } catch (_) {
        if (tmp.existsSync()) {
          try {
            tmp.deleteSync();
          } catch (_) {}
        }
        file.writeAsStringSync(encoded, flush: true);
      }
    } catch (error) {
      AppLogger.warn(
        'Failed to persist preferences to disk',
        tag: 'PlatformEnv',
        context: {'path': file.path, 'error': error.toString()},
      );
    }
  }
}

/// Real `dart:io` connectivity monitor using active network interface checks
/// and optional host reachability lookup.
class IoPlatformConnectivityMonitor {
  static const String _configuredReachabilityHost = String.fromEnvironment(
    'SITEPULSE_CONNECTIVITY_HOST',
  );

  final Future<bool> Function() _probe;
  final Duration pollInterval;
  final bool _monitoringEnabled;
  final StreamController<bool> _controller;

  bool _isOffline = false;
  Timer? _timer;
  Future<bool>? _inFlight;
  bool _disposed = false;

  IoPlatformConnectivityMonitor({
    Future<bool> Function()? probe,
    this.pollInterval = const Duration(seconds: 5),
    bool? enableMonitoring,
  }) : _probe = probe ?? defaultOfflineProbe,
       _monitoringEnabled =
           enableMonitoring ?? !IoPlatformPreferencesStore.isFlutterTest,
       _controller = StreamController<bool>.broadcast();

  /// Returns `true` when the device appears offline according to `dart:io`.
  static Future<bool> defaultOfflineProbe({
    Future<List<NetworkInterface>> Function()? listInterfaces,
    Future<List<InternetAddress>> Function(String host)? lookupHost,
    String? reachabilityHost,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    try {
      final interfaces =
          await (listInterfaces ??
              () => NetworkInterface.list(
                includeLoopback: false,
                includeLinkLocal: false,
              ))();
      if (interfaces.isEmpty) {
        return true;
      }
      final host = reachabilityHost ?? _configuredReachabilityHost;
      if (host.isNotEmpty) {
        final addresses = await (lookupHost ?? InternetAddress.lookup)(
          host,
        ).timeout(timeout);
        return addresses.isEmpty;
      }
      return false;
    } on SocketException {
      return true;
    } on TimeoutException {
      return true;
    } catch (error) {
      AppLogger.warn(
        'Connectivity probe failed unexpectedly',
        tag: 'PlatformEnv',
        context: {'error': error.toString()},
      );
      return false;
    }
  }

  bool get isOffline => _isOffline;

  Stream<bool> get changes {
    if (_disposed) return const Stream<bool>.empty();
    return Stream<bool>.multi((multi) {
      final sub = _controller.stream.listen(
        multi.add,
        onError: multi.addError,
        onDone: multi.close,
      );
      _startMonitoring();
      multi.onCancel = () async {
        await sub.cancel();
        if (!_controller.hasListener) {
          _stopMonitoring();
        }
      };
    }, isBroadcast: true);
  }

  void _startMonitoring() {
    if (_disposed || !_monitoringEnabled || _timer != null) return;
    unawaited(refresh());
    _timer = Timer.periodic(pollInterval, (_) => unawaited(refresh()));
  }

  void _stopMonitoring() {
    _timer?.cancel();
    _timer = null;
  }

  Future<bool> refresh() {
    if (_disposed) return Future<bool>.value(_isOffline);
    final active = _inFlight;
    if (active != null) return active;
    final future = _runProbe();
    _inFlight = future;
    return future;
  }

  Future<bool> _runProbe() async {
    try {
      final offline = await _probe();
      if (!_disposed && offline != _isOffline) {
        _isOffline = offline;
        if (_controller.hasListener && !_controller.isClosed) {
          _controller.add(offline);
        }
      }
      return _isOffline;
    } finally {
      _inFlight = null;
    }
  }

  void dispose() {
    _disposed = true;
    _stopMonitoring();
    if (!_controller.isClosed) {
      _controller.close();
    }
  }
}

IoPlatformPreferencesStore _preferencesStore = IoPlatformPreferencesStore();
IoPlatformConnectivityMonitor _connectivityMonitor =
    IoPlatformConnectivityMonitor();

/// Reads a saved preference from the local JSON preferences file.
String? readPreference(String key) => _preferencesStore.read(key);

/// Saves a preference to the local JSON preferences file; `null` removes it.
void writePreference(String key, String? value) =>
    _preferencesStore.write(key, value);

/// Returns the latest detected platform offline status.
bool isPlatformOffline() => _connectivityMonitor.isOffline;

/// Emits `true` when the platform goes offline and `false` when it comes back.
Stream<bool> platformOfflineChanges() => _connectivityMonitor.changes;

/// Runs a connectivity probe now and emits any state transition to listeners.
Future<bool> refreshPlatformConnectivity() => _connectivityMonitor.refresh();

/// Saving files is only wired up for the web build.
bool downloadBytes(String filename, List<int> bytes, String mimeType) => false;

/// Opening external pages is only wired up for the web build.
bool openUrlInNewTab(String url) => false;

@visibleForTesting
void configurePlatformEnvForTest({
  Directory? preferencesDirectory,
  Future<bool> Function()? offlineProbe,
  Duration pollInterval = const Duration(seconds: 5),
  bool enableConnectivityMonitoring = false,
}) {
  if (preferencesDirectory != null) {
    _preferencesStore = IoPlatformPreferencesStore(
      directory: preferencesDirectory,
    );
  }
  _connectivityMonitor.dispose();
  _connectivityMonitor = IoPlatformConnectivityMonitor(
    probe: offlineProbe,
    pollInterval: pollInterval,
    enableMonitoring: enableConnectivityMonitoring,
  );
}

@visibleForTesting
void resetPlatformPreferencesCacheForTest() {
  _preferencesStore.resetCache();
}

@visibleForTesting
void resetPlatformEnvForTest() {
  _connectivityMonitor.dispose();
  _preferencesStore = IoPlatformPreferencesStore();
  _connectivityMonitor = IoPlatformConnectivityMonitor();
}
