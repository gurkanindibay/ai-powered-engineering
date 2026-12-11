import 'dart:convert';

import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/professional_models.dart';
import 'package:sitepulse_domain/domain/repositories/professional_repository.dart';

import '../datasources/sitepulse_api_client.dart';

/// Concrete [ProfessionalRepository] over the SitePulse API.
class ApiProfessionalRepository implements ProfessionalRepository {
  ApiProfessionalRepository({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  final SitePulseApiClient _client;

  static const _timeout = Duration(seconds: 15);
  static const _base = '/api/v1/site-admin/professionals';
  static const _json = {'Content-Type': 'application/json'};

  static String _role(UserRole role) => switch (role) {
    UserRole.accountant => 'ACCOUNTANT',
    UserRole.auditor => 'AUDITOR',
    UserRole.siteManager => 'SITE_MANAGER',
    UserRole.saasAdmin => 'SAAS_ADMIN',
    UserRole.homeOwner => 'HOME_OWNER',
    UserRole.homeResident => 'HOME_RESIDENT',
  };

  Future<dynamic> _get(String path) async =>
      _client.decode(await _client.get(_client.uri(path)).timeout(_timeout));

  Future<dynamic> _post(String path, [Object? body]) async => _client.decode(
    await _client
        .post(
          _client.uri(path),
          headers: _json,
          body: json.encode(body ?? const <String, dynamic>{}),
        )
        .timeout(_timeout),
  );

  @override
  Future<List<ProfessionalAccount>> list() async =>
      ((await _get(_base)) as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(ProfessionalAccount.fromJson)
          .toList();

  @override
  Future<bool> invite({
    required String email,
    required String fullName,
    required UserRole role,
    DataAgreement? agreement,
  }) async {
    final answer = await _post(_base, {
      'email': email,
      'full_name': fullName,
      'role': _role(role),
      if (agreement != null) 'agreement': agreement.toJson(),
    });
    return (answer as Map<String, dynamic>)['delivery'] == 'SENT';
  }

  @override
  Future<bool> resend(String userId, UserRole role) async {
    final answer = await _post('$_base/$userId/${_role(role)}/resend');
    return (answer as Map<String, dynamic>)['delivery'] == 'SENT';
  }

  @override
  Future<void> remove(String userId, UserRole role) async {
    _client.decode(
      await _client
          .delete(_client.uri('$_base/$userId/${_role(role)}'))
          .timeout(_timeout),
    );
  }

  @override
  Future<void> recordAgreement(String userId, DataAgreement agreement) async {
    _client.decode(
      await _client
          .put(
            _client.uri('$_base/$userId/agreement'),
            headers: _json,
            body: json.encode(agreement.toJson()),
          )
          .timeout(_timeout),
    );
  }

  @override
  Future<List<AccountProfile>> profiles() async =>
      ((await _get('/api/v1/auth/profiles')) as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(AccountProfile.fromJson)
          .toList();

  @override
  Future<void> switchProfile(String siteId, UserRole role) async {
    await _post('/api/v1/auth/switch-profile', {
      'site_id': siteId,
      'role': _role(role),
    });
  }

  @override
  Future<Map<String, dynamic>> currentUser() async =>
      (await _get('/api/v1/auth/me')) as Map<String, dynamic>;
}
