import 'dart:convert';

import 'package:sitepulse_domain/domain/models/public_registration_models.dart';

import 'sitepulse_api_client.dart';

/// Remote datasource for public site and unit-scoped self-registration endpoints.
class PublicRegistrationRemoteDatasource {
  PublicRegistrationRemoteDatasource({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  final SitePulseApiClient _client;
  static const _timeout = Duration(seconds: 15);
  static const _jsonHeaders = {'Content-Type': 'application/json'};

  /// Calls `POST /api/v1/public/invitations/check`. The token travels in the
  /// body so that it does not end up in access logs.
  Future<InvitationPreview> checkInvitation(
    PublicRegistrationRouteTarget target,
  ) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/public/invitations/check'),
          headers: _jsonHeaders,
          body: jsonEncode({
            'token': target.token,
            'site_slug': target.siteSlug,
            if (target.isUnitInvite) 'unit_id': target.unitId,
          }),
        )
        .timeout(_timeout);
    return InvitationPreview.fromJson(_client.decodeMap(response));
  }

  /// Submits `POST /api/v1/registration/submit/{slug}`.
  Future<PendingSelfRegistrationResult> submitSiteRegistration(
    SiteSelfRegistrationRequest request,
  ) async {
    final slug = Uri.encodeComponent(request.siteSlug);
    final response = await _client
        .post(
          _client.uri('/api/v1/registration/submit/$slug'),
          headers: _jsonHeaders,
          body: jsonEncode(request.toJson()),
        )
        .timeout(_timeout);
    final decoded = _client.decodeMap(response);
    return PendingSelfRegistrationResult.fromJson(decoded);
  }

  /// Submits `POST /api/v1/home-residents/register`.
  Future<UnitResidentRegistrationResult> registerUnitResident(
    UnitResidentRegistrationRequest request,
  ) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/home-residents/register'),
          headers: _jsonHeaders,
          body: jsonEncode(request.toJson()),
        )
        .timeout(_timeout);
    final decoded = _client.decodeMap(response);
    return UnitResidentRegistrationResult.fromJson(decoded);
  }
}
