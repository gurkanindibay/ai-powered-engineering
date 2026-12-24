import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import '../services/platform_env.dart';
import 'http_client_factory.dart';

/// Preference marking that this browser holds (or recently held) a signed-in
/// session. Without it the startup cookie probe (`POST /api/v1/auth/refresh`)
/// cannot succeed, so it is skipped and no needless 401 is produced (#1407).
const sessionHintPreferenceKey = 'session_hint';

/// One-time marker: set once the startup probe has answered definitively. A
/// browser signed in before the hint existed has a valid refresh cookie but no
/// hint, so it is allowed one probe while this marker is absent (#1407).
const sessionHintMigratedKey = 'session_hint_migrated';

/// Writes the hint only when it is missing, not on every token renewal.
void _rememberSession() {
  if (readPreference(sessionHintPreferenceKey) == null) {
    writePreference(sessionHintPreferenceKey, '1');
  }
}

/// Holds per-client authentication tokens, epoch counters, and auth event streams.
class SessionStore {
  final bool allowCookieRefresh;
  String? _accessToken;
  String? _refreshToken;
  int _sessionEpoch = 0;
  Future<bool>? _renewal;
  final _expired = StreamController<void>.broadcast(sync: true);
  final _passwordChangeRequired = StreamController<void>.broadcast(sync: true);

  SessionStore({this.allowCookieRefresh = kIsWeb});

  Stream<void> get sessionExpired => _expired.stream;
  Stream<void> get passwordChangeRequired => _passwordChangeRequired.stream;

  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  int get sessionEpoch => _sessionEpoch;

  void setSession(Map<String, dynamic> data) {
    final access = data['access_token'];
    final refresh = data['refresh_token'];
    if (access is! String || access.isEmpty) {
      throw const FormatException('Invalid server session');
    }
    if (!allowCookieRefresh && (refresh is! String || refresh.isEmpty)) {
      throw const FormatException('Invalid server session');
    }
    _sessionEpoch++;
    _renewal = null;
    _accessToken = access;
    _refreshToken = allowCookieRefresh ? null : refresh as String;
    _rememberSession();
  }

  void setAccessToken(String? token) {
    clearSession();
    _accessToken = token == null || token.isEmpty ? null : token;
  }

  /// Stores an in-memory access token restored from an HttpOnly refresh cookie.
  void setRestoredSession(String accessToken, {String? refreshToken}) {
    if (accessToken.isEmpty) {
      throw const FormatException('Invalid restored access token');
    }
    _sessionEpoch++;
    _renewal = null;
    _accessToken = accessToken;
    _refreshToken = (!allowCookieRefresh &&
            refreshToken != null &&
            refreshToken.isNotEmpty)
        ? refreshToken
        : null;
    _rememberSession();
  }

  void clearSession() {
    _sessionEpoch++;
    _renewal = null;
    _accessToken = null;
    _refreshToken = null;
  }

  void notifyPasswordChangeRequired() => _passwordChangeRequired.add(null);

  void expireIfEpochUnchanged(int epoch) {
    if (_sessionEpoch == epoch) {
      clearSession();
      writePreference(sessionHintPreferenceKey, null);
      _expired.add(null);
    }
  }

  Future<bool> runRenewal(
    Future<bool> Function(String? refreshToken, int epoch) action,
  ) async {
    final token = _refreshToken;
    final epoch = _sessionEpoch;
    if (token == null && !allowCookieRefresh) return false;
    final existing = _renewal;
    final Future<bool> renewal = existing ?? (_renewal = action(token, epoch));
    final renewed = await renewal;
    if (identical(_renewal, renewal)) {
      _renewal = null;
    }
    return renewed;
  }

  void completeRenewal(int epoch, String access, [String? refresh]) {
    if (epoch != _sessionEpoch) return;
    _accessToken = access;
    if (allowCookieRefresh) {
      _refreshToken = null;
    } else if (refresh != null && refresh.isNotEmpty) {
      _refreshToken = refresh;
    }
  }
}

/// Instantiable HTTP client for the SitePulse backend with constructor-injected
/// transport and [SessionStore].
class SitePulseApiClient {
  static const String _configuredBaseUrl = String.fromEnvironment(
    'SITEPULSE_API_BASE_URL',
  );

  /// Default shared session store and client used by legacy adapters until
  /// all callers inject dedicated dependencies.
  static final SessionStore defaultSessionStore = SessionStore();
  static final SitePulseApiClient shared = SitePulseApiClient(
    sessionStore: defaultSessionStore,
  );

  final SessionStore sessionStore;
  final String? baseUrlOverride;
  http.Client _transport;

  /// Legacy test hook used by `ApiClient.transport`; prefer constructor
  /// injection (`SitePulseApiClient(transport: ...)`) in new code.
  // ignore: unnecessary_getters_setters
  http.Client get transport => _transport;
  @visibleForTesting
  set transport(http.Client value) => _transport = value;

  SitePulseApiClient({
    http.Client? transport,
    SessionStore? sessionStore,
    this.baseUrlOverride,
  }) : _transport = transport ?? createHttpClient(),
       sessionStore = sessionStore ?? SessionStore();

  String? get accessToken => sessionStore.accessToken;

  String get baseUrl {
    final configuredUrl = baseUrlOverride ?? _configuredBaseUrl;
    if (configuredUrl.isNotEmpty) {
      final configured = Uri.parse(configuredUrl);
      const e2e = bool.fromEnvironment('E2E');
      if (!configured.hasAuthority ||
          configured.userInfo.isNotEmpty ||
          configured.hasQuery ||
          configured.hasFragment ||
          !['http', 'https'].contains(configured.scheme) ||
          (kReleaseMode && !e2e && configured.scheme != 'https')) {
        throw StateError('A valid HTTPS API origin is required.');
      }
      return configuredUrl.endsWith('/')
          ? configuredUrl.substring(0, configuredUrl.length - 1)
          : configuredUrl;
    }
    if (kReleaseMode) {
      throw StateError(
        'SITEPULSE_API_BASE_URL must be provided for release builds (HTTPS only).',
      );
    }
    return 'http://${_developmentHost()}:8080';
  }

  static String _developmentHost() {
    if (kIsWeb) {
      final host = Uri.base.host;
      return (host.isNotEmpty && host != '0.0.0.0') ? host : 'localhost';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return '10.0.2.2';
    }
    return 'localhost';
  }

  Uri uri(String path, [Map<String, dynamic>? queryParameters]) {
    final base = Uri.parse(baseUrl);
    final query = queryParameters?.map(
      (k, v) => MapEntry(k, v?.toString() ?? ''),
    );
    return base.replace(
      path: '${base.path}$path',
      queryParameters: (query == null || query.isEmpty) ? null : query,
    );
  }

  Map<String, String> headers([Map<String, String>? extra]) {
    final merged = <String, String>{...?extra};
    merged.putIfAbsent('x-request-id', () => AppLogger.newTraceId());
    final token = sessionStore.accessToken;
    if (token != null) {
      merged['Authorization'] = 'Bearer $token';
    }
    return merged;
  }

  Future<void> logout() async {
    final reqHeaders = headers(null);
    sessionStore.clearSession();
    writePreference(sessionHintPreferenceKey, null);
    try {
      await transport
          .post(uri('/api/v1/auth/logout'), headers: reqHeaders)
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Offline logout clears local credentials; the server session expires normally.
    }
  }

  /// Attempts to restore an in-memory access token on startup using the
  /// browser's `HttpOnly` refresh cookie (`POST /api/v1/auth/refresh`).
  ///
  /// The cookie cannot be read from script, so a locally stored session hint
  /// stands in for it: a browser that never signed in skips the probe.
  Future<bool> restoreSessionFromCookie({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (readPreference(sessionHintPreferenceKey) == null &&
        readPreference(sessionHintMigratedKey) != null) {
      return false;
    }
    try {
      final response = await transport
          .post(
            uri('/api/v1/auth/refresh'),
            headers: headers({'Content-Type': 'application/json'}),
            body: '{}',
          )
          .timeout(timeout);
      if (response.statusCode != 200) {
        // Only a definitive rejection ends the hint; a transient 5xx keeps it so
        // the next start can still recover from the valid refresh cookie.
        // 204: the browser sent no refresh cookie at all.
        if (response.statusCode == 401 || response.statusCode == 204) {
          writePreference(sessionHintPreferenceKey, null);
          writePreference(sessionHintMigratedKey, '1');
        }
        return false;
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final access = data['access_token'];
      final refresh = data['refresh_token'];
      if (access is! String || access.isEmpty) {
        return false;
      }
      sessionStore.setRestoredSession(
        access,
        refreshToken: refresh is String && refresh.isNotEmpty ? refresh : null,
      );
      writePreference(sessionHintMigratedKey, '1');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _refreshToken(String? token, int epoch) async {
    try {
      final useBodyToken =
          !sessionStore.allowCookieRefresh && token != null && token.isNotEmpty;
      final body = useBodyToken ? jsonEncode({'refresh_token': token}) : '{}';
      final response = await transport
          .post(
            uri('/api/v1/auth/refresh'),
            headers: const {'Content-Type': 'application/json'},
            body: body,
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200 || epoch != sessionStore.sessionEpoch) {
        return false;
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final access = data['access_token'];
      final refresh = data['refresh_token'];
      if (access is! String || access.isEmpty) {
        return false;
      }
      if (useBodyToken && (refresh is! String || refresh.isEmpty)) {
        return false;
      }
      sessionStore.completeRenewal(
        epoch,
        access,
        refresh is String && refresh.isNotEmpty ? refresh : null,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<http.Response> _send(
    Uri url,
    Future<http.Response> Function(Map<String, String>) send,
    Map<String, String>? extraHeaders,
  ) async {
    if (url.origin != Uri.parse(baseUrl).origin) {
      throw ArgumentError(
        'Credentials may only be sent to the configured API origin.',
      );
    }
    final reqHeaders = headers(extraHeaders);
    final traceId = reqHeaders['x-request-id'];
    final stopwatch = Stopwatch()..start();

    AppLogger.debug(
      '--> HTTP request: ${url.path}',
      tag: 'ApiClient',
      traceId: traceId,
      context: {'origin': url.origin, 'query': url.queryParameters},
    );

    final attemptedToken = sessionStore.accessToken;
    final epoch = sessionStore.sessionEpoch;
    http.Response response;
    try {
      response = await send(reqHeaders);
      reportPlatformTransportConnectivity(true);
    } catch (e, stack) {
      stopwatch.stop();
      // Let the connectivity probe confirm outages after slow requests.
      if (e is http.ClientException ||
          e.runtimeType.toString().contains('SocketException')) {
        reportPlatformTransportConnectivity(false);
      }
      AppLogger.error(
        '<-- Network failure: ${url.path} (${stopwatch.elapsedMilliseconds}ms)',
        tag: 'ApiClient',
        traceId: traceId,
        error: e,
        stackTrace: stack,
      );
      rethrow;
    }

    _ensureSessionUnchanged(epoch, attemptedToken);

    stopwatch.stop();
    final respTraceId = response.headers['x-request-id'] ?? traceId;
    if (response.statusCode >= 500) {
      AppLogger.error(
        '<-- ${response.statusCode} ${url.path} (${stopwatch.elapsedMilliseconds}ms)',
        tag: 'ApiClient',
        traceId: respTraceId,
      );
    } else if (response.statusCode >= 400) {
      AppLogger.warn(
        '<-- ${response.statusCode} ${url.path} (${stopwatch.elapsedMilliseconds}ms)',
        tag: 'ApiClient',
        traceId: respTraceId,
      );
    } else {
      AppLogger.info(
        '<-- ${response.statusCode} ${url.path} (${stopwatch.elapsedMilliseconds}ms)',
        tag: 'ApiClient',
        traceId: respTraceId,
      );
    }

    if (response.statusCode == 403 &&
        attemptedToken != null &&
        response.body.contains('PASSWORD_CHANGE_REQUIRED')) {
      sessionStore.notifyPasswordChangeRequired();
      return response;
    }
    if (response.statusCode != 401 ||
        attemptedToken == null ||
        const {
          '/api/v1/auth/login',
          '/api/v1/auth/google',
          '/api/v1/auth/register',
          '/api/v1/auth/refresh',
        }.contains(url.path)) {
      return response;
    }
    if (sessionStore.accessToken != attemptedToken &&
        sessionStore.accessToken != null) {
      return _retry(send, extraHeaders);
    }
    final renewed = await sessionStore.runRenewal(_refreshToken);
    _ensureSessionUnchanged(epoch, attemptedToken);
    if (renewed) {
      return _retry(send, extraHeaders);
    }
    sessionStore.expireIfEpochUnchanged(epoch);
    return response;
  }

  Future<http.Response> _retry(
    Future<http.Response> Function(Map<String, String>) send,
    Map<String, String>? extraHeaders,
  ) async {
    final token = sessionStore.accessToken;
    final epoch = sessionStore.sessionEpoch;
    final response = await send(headers(extraHeaders));
    _ensureSessionUnchanged(epoch, token);
    if (response.statusCode == 401 &&
        sessionStore.sessionEpoch == epoch &&
        sessionStore.accessToken == token) {
      sessionStore.expireIfEpochUnchanged(epoch);
    }
    return response;
  }

  void _ensureSessionUnchanged(int epoch, String? sessionToken) {
    if (sessionToken != null && sessionStore.sessionEpoch != epoch) {
      throw const AuthException();
    }
  }

  Future<http.Response> get(Uri url, {Map<String, String>? headers}) =>
      _send(url, (h) => transport.get(url, headers: h), headers);

  Future<http.Response> post(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => _send(
    url,
    (h) => transport.post(url, headers: h, body: body, encoding: encoding),
    headers,
  );

  Future<http.Response> put(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => _send(
    url,
    (h) => transport.put(url, headers: h, body: body, encoding: encoding),
    headers,
  );

  Future<http.Response> patch(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => _send(
    url,
    (h) => transport.patch(url, headers: h, body: body, encoding: encoding),
    headers,
  );

  Future<http.Response> delete(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => _send(
    url,
    (h) => transport.delete(url, headers: h, body: body, encoding: encoding),
    headers,
  );

  String newIdempotencyKey() {
    final rnd = Random.secure();
    return List<int>.generate(
      16,
      (_) => rnd.nextInt(256),
    ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<http.Response> postIdempotent(
    Uri url, {
    required Object body,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final reqHeaders = {
      'Content-Type': 'application/json',
      'Idempotency-Key': newIdempotencyKey(),
    };
    try {
      return await post(url, headers: reqHeaders, body: body).timeout(timeout);
    } on TimeoutException {
      return await post(url, headers: reqHeaders, body: body).timeout(timeout);
    }
  }

  static dynamic decodeResponse(http.Response response) {
    final bodyText = utf8.decode(response.bodyBytes);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (bodyText.trim().isEmpty) return null;
      try {
        return json.decode(bodyText);
      } catch (_) {
        throw const InvalidServerResponseException();
      }
    }

    String? code;
    String? message;
    String? traceId;
    Map<String, dynamic>? details;

    try {
      final decoded = json.decode(bodyText);
      if (decoded is Map<String, dynamic>) {
        if (decoded['error'] is Map<String, dynamic>) {
          final err = decoded['error'] as Map<String, dynamic>;
          code = err['code']?.toString();
          message = err['message']?.toString();
          traceId = err['trace_id']?.toString();
          if (err['details'] is Map<String, dynamic>) {
            details = err['details'] as Map<String, dynamic>;
          }
        } else if (decoded['error'] is String) {
          message = decoded['error'] as String;
        } else if (decoded['message'] != null) {
          message = decoded['message'].toString();
        }
      }
    } catch (_) {
      final trimmed = bodyText.trim();
      if (trimmed.isNotEmpty) {
        message = trimmed;
      }
    }

    final resolvedMessage = message != null && message.isNotEmpty
        ? message
        : '';
    final resolvedCode =
        code ??
        (resolvedMessage.isEmpty ? 'HTTP_${response.statusCode}' : null);

    traceId ??= response.headers['x-request-id'];

    final errorContext = <String, dynamic>{'status': response.statusCode};
    if (resolvedCode != null) errorContext['code'] = resolvedCode;
    if (details != null) errorContext['details'] = details;

    AppLogger.error(
      'API request failed with status ${response.statusCode}',
      tag: 'ApiClient',
      traceId: traceId,
      context: errorContext,
    );

    throw ApiException(
      message: resolvedMessage,
      statusCode: response.statusCode,
      code: resolvedCode,
      traceId: traceId,
      details: details,
    );
  }

  dynamic decode(http.Response response) => decodeResponse(response);

  Map<String, dynamic> decodeMap(http.Response response) {
    final result = decode(response);
    if (result is! Map<String, dynamic>) {
      throw const InvalidServerResponseException();
    }
    return result;
  }

  List<dynamic> decodeList(http.Response response) {
    final result = decode(response);
    if (result is! List) {
      throw const InvalidServerResponseException();
    }
    return result;
  }
}
