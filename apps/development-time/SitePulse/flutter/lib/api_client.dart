import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
export 'package:sitepulse_domain/domain/errors/app_exception.dart';
export 'package:sitepulse_data/logging/app_logger.dart';

/// Legacy static adapter forwarding to [SitePulseApiClient.shared] while the
/// remaining `DashboardController` methods are decomposed onto injected
/// repositories.
class ApiClient {
  ApiClient._();

  static SitePulseApiClient get shared {
    ensureDataRepositoriesRegistered();
    return SitePulseApiClient.shared;
  }

  static Stream<void> get sessionExpired => shared.sessionStore.sessionExpired;

  /// Fires when the server answers `403 PASSWORD_CHANGE_REQUIRED`.
  static Stream<void> get passwordChangeRequired =>
      shared.sessionStore.passwordChangeRequired;

  @visibleForTesting
  static http.Client get transport => shared.transport;

  @visibleForTesting
  static set transport(http.Client value) {
    ensureDataRepositoriesRegistered();
    // ignore: invalid_use_of_visible_for_testing_member
    SitePulseApiClient.shared.transport = value;
  }

  static void setSession(Map<String, dynamic> data) =>
      shared.sessionStore.setSession(data);

  static void clearSession() => shared.sessionStore.clearSession();

  static Future<void> logout() => shared.logout();

  static String? get accessToken => shared.accessToken;

  static void setAccessToken(String? token) =>
      shared.sessionStore.setAccessToken(token);

  static String get baseUrl => shared.baseUrl;

  /// Builds a backend URI from a path (starting with `/`) and optional query parameters.
  static Uri uri(String path, [Map<String, dynamic>? queryParameters]) =>
      shared.uri(path, queryParameters);

  static Future<http.Response> get(Uri url, {Map<String, String>? headers}) =>
      shared.get(url, headers: headers);

  static Future<http.Response> post(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => shared.post(url, headers: headers, body: body, encoding: encoding);

  static Future<http.Response> put(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => shared.put(url, headers: headers, body: body, encoding: encoding);

  static Future<http.Response> patch(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => shared.patch(url, headers: headers, body: body, encoding: encoding);

  static Future<http.Response> delete(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
  }) => shared.delete(url, headers: headers, body: body, encoding: encoding);

  /// Random key identifying one user action, so a retried request is applied once.
  static String newIdempotencyKey() => shared.newIdempotencyKey();

  /// POSTs a money-moving request with an `Idempotency-Key`; on timeout the same
  /// request is retried once with the same key, so the server applies it once.
  static Future<http.Response> postIdempotent(
    Uri url, {
    required Object body,
    Duration timeout = const Duration(seconds: 8),
  }) => shared.postIdempotent(url, body: body, timeout: timeout);

  /// Decodes an HTTP response body into parsed JSON or throws [ApiException].
  static dynamic decode(http.Response response) =>
      SitePulseApiClient.decodeResponse(response);

  static Map<String, dynamic> decodeMap(http.Response response) =>
      shared.decodeMap(response);

  static List<dynamic> decodeList(http.Response response) =>
      shared.decodeList(response);
}
