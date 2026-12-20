import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sitepulse_data/logging/app_logger.dart';

/// JSON-file-backed preference store for mobile and desktop (`dart:io`) builds.
class IoPlatformPreferencesStore {
  static final Directory _testDirectory =
      Directory.systemTemp.createTempSync('sitepulse_test_');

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

  /// Resolves a durable app-private or per-test directory without external plugins.
  static Directory resolveDefaultDirectory({
    bool? isFlutterTestOverride,
    bool? isWindowsOverride,
    bool? isAndroidOverride,
    bool? isIOSOverride,
    Map<String, String>? environmentOverride,
    Directory? systemTempOverride,
  }) {
    final testMode = isFlutterTestOverride ?? isFlutterTest;
    final env = environmentOverride ?? Platform.environment;
    final temp = systemTempOverride ?? Directory.systemTemp;
    if (testMode) {
      return systemTempOverride?.createTempSync('sitepulse_test_') ??
          _testDirectory;
    }
    if (isWindowsOverride ?? Platform.isWindows) {
      final appData = env['APPDATA'] ?? env['LOCALAPPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return Directory('$appData${Platform.pathSeparator}SitePulse');
      }
    }
    if (isAndroidOverride ?? Platform.isAndroid) {
      // Flutter sets TMPDIR/systemTemp to Context.getCacheDir() on Android;
      // its sibling `files` directory maps to durable Context.getFilesDir().
      final normalized = temp.path.replaceAll('\\', '/');
      final appRoot =
          (normalized.endsWith('/cache') || normalized.endsWith('/code_cache'))
          ? temp.parent
          : temp;
      return Directory(
        '${appRoot.path}${Platform.pathSeparator}files${Platform.pathSeparator}sitepulse',
      );
    }
    if (isIOSOverride ?? Platform.isIOS) {
      final home = env['HOME'];
      if (home != null && home.isNotEmpty && home != '/') {
        return Directory(
          '$home${Platform.pathSeparator}Library'
          '${Platform.pathSeparator}Application Support'
          '${Platform.pathSeparator}sitepulse',
        );
      }
    }
    final xdgConfig = env['XDG_CONFIG_HOME'];
    if (xdgConfig != null && xdgConfig.isNotEmpty) {
      return Directory('$xdgConfig${Platform.pathSeparator}sitepulse');
    }
    final home = env['HOME'];
    if (home != null && home.isNotEmpty && home != '/') {
      return Directory('$home${Platform.pathSeparator}.sitepulse');
    }
    return Directory('${temp.path}${Platform.pathSeparator}sitepulse');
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

/// Real `dart:io` connectivity monitor using active network interfaces,
/// bounded HTTP/TCP reachability checks, and transport failure signals.
class IoPlatformConnectivityMonitor {
  static const String _configuredApiBaseUrl = String.fromEnvironment(
    'SITEPULSE_API_BASE_URL',
  );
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
    this.pollInterval = const Duration(seconds: 30),
    bool? enableMonitoring,
  }) : _probe = probe ?? defaultOfflineProbe,
       _monitoringEnabled =
           enableMonitoring ?? !IoPlatformPreferencesStore.isFlutterTest,
       _controller = StreamController<bool>.broadcast();

  /// Resolves the bounded reachability URI for the backend health endpoint.
  static Uri defaultReachabilityUri({
    String? baseUrlOverride,
    bool? isAndroidOverride,
  }) {
    final configured = baseUrlOverride ?? _configuredApiBaseUrl;
    if (configured.isNotEmpty) {
      final base = Uri.parse(configured);
      final normalizedPath = base.path.endsWith('/')
          ? base.path.substring(0, base.path.length - 1)
          : base.path;
      return base.replace(path: '$normalizedPath/api/v1/health');
    }
    final android = isAndroidOverride ?? Platform.isAndroid;
    final host = android ? '10.0.2.2' : 'localhost';
    return Uri.parse('http://$host:8080/api/v1/health');
  }

  /// Returns `true` when the device appears offline according to `dart:io`:
  /// either no non-loopback interface is active, DNS lookup fails, or the
  /// bounded reachability probe to the API endpoint fails/times out.
  static Future<bool> defaultOfflineProbe({
    Future<List<NetworkInterface>> Function()? listInterfaces,
    Future<List<InternetAddress>> Function(String host)? lookupHost,
    Future<bool> Function(Uri uri, Duration timeout)? checkReachability,
    String? reachabilityHost,
    Uri? reachabilityUri,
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
        if (addresses.isEmpty) {
          return true;
        }
      }
      final uri = reachabilityUri ?? defaultReachabilityUri();
      final reachable = await (checkReachability ?? _socketReachable)(
        uri,
        timeout,
      );
      return !reachable;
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

  static Future<bool> _socketReachable(Uri uri, Duration timeout) async {
    if (uri.host.isEmpty) return false;
    final port = uri.hasPort
        ? uri.port
        : (uri.scheme == 'https' ? 443 : 80);
    final socket = await Socket.connect(uri.host, port, timeout: timeout);
    socket.destroy();
    return true;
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

  void reportTransportConnectivity(bool online) {
    if (_disposed || !_monitoringEnabled) return;
    _applyOffline(!online);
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
      if (!_disposed) {
        _applyOffline(offline);
      }
      return _isOffline;
    } finally {
      _inFlight = null;
    }
  }

  void _applyOffline(bool offline) {
    if (offline == _isOffline) return;
    _isOffline = offline;
    if (_controller.hasListener && !_controller.isClosed) {
      _controller.add(offline);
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

/// Signals immediate transport reachability changes from HTTP client calls.
void reportPlatformTransportConnectivity(bool online) =>
    _connectivityMonitor.reportTransportConnectivity(online);

/// Saving files is only wired up for the web build.
bool downloadBytes(String filename, List<int> bytes, String mimeType) => false;

/// Opening external pages is only wired up for the web build.
bool openUrlInNewTab(String url) => false;

@visibleForTesting
void configurePlatformEnvForTest({
  Directory? preferencesDirectory,
  Future<bool> Function()? offlineProbe,
  Duration pollInterval = const Duration(seconds: 30),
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
