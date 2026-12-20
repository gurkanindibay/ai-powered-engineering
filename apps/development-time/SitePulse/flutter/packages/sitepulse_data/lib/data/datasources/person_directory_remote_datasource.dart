import 'dart:convert';

import 'package:sitepulse_domain/domain/models/person_directory_models.dart';
import 'sitepulse_api_client.dart';

/// Remote datasource for site-admin person directory, cards, activation, merge,
/// preferences, duplicate detection, and bulk CSV import.
class PersonDirectoryRemoteDatasource {
  final SitePulseApiClient _client;

  PersonDirectoryRemoteDatasource({SitePulseApiClient? client})
      : _client = client ?? SitePulseApiClient.shared;

  static const _json = {'Content-Type': 'application/json'};

  Future<DirectoryPage> directory({
    String query = '',
    String? role,
    String? login,
    int page = 1,
    int pageSize = 25,
  }) async {
    final response = await _client
        .get(_client.uri('/api/v1/site-admin/persons', {
          if (query.trim().isNotEmpty) 'q': query.trim(),
          'role': ?role,
          'login': ?login,
          'page': '$page',
          'page_size': '$pageSize',
        }))
        .timeout(const Duration(seconds: 15));
    return DirectoryPage.fromJson(_client.decodeMap(response));
  }

  Future<PersonProfile> profile(int personId) async {
    final response = await _client
        .get(_client.uri('/api/v1/site-admin/persons/$personId'))
        .timeout(const Duration(seconds: 15));
    return PersonProfile.fromJson(_client.decodeMap(response));
  }

  Future<List<int>> exportCsv({
    String query = '',
    String? role,
    String? login,
  }) async {
    final response = await _client
        .get(_client.uri('/api/v1/site-admin/persons/export', {
          if (query.trim().isNotEmpty) 'q': query.trim(),
          'role': ?role,
          'login': ?login,
        }))
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) _client.decode(response);
    return response.bodyBytes;
  }

  Future<String?> resendActivation(String unitId, {bool tenant = false}) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/site-admin/home-owners/$unitId/resend-activation'),
          headers: _json,
          body: jsonEncode({'role': tenant ? 'TENANT' : 'OWNER'}),
        )
        .timeout(const Duration(seconds: 15));
    final data = _client.decode(response);
    return data is Map<String, dynamic> ? data['status']?.toString() : null;
  }

  Future<String?> openLogin(int personId) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/site-admin/persons/$personId/login'),
          headers: _json,
        )
        .timeout(const Duration(seconds: 15));
    final data = _client.decode(response);
    return data is Map<String, dynamic> ? data['status']?.toString() : null;
  }

  Future<void> removeLogin(int personId) async {
    final response = await _client
        .delete(_client.uri('/api/v1/site-admin/persons/$personId/login'))
        .timeout(const Duration(seconds: 15));
    _client.decode(response);
  }

  Future<String?> setNationalId(int personId, String nationalId) async {
    final response = await _client
        .put(
          _client.uri('/api/v1/site-admin/persons/$personId/national-id'),
          headers: _json,
          body: jsonEncode({
            'national_id': nationalId.trim().isEmpty ? null : nationalId.trim(),
          }),
        )
        .timeout(const Duration(seconds: 15));
    final data = _client.decode(response);
    return data is Map<String, dynamic>
        ? data['national_id_masked']?.toString()
        : null;
  }

  Future<int?> mergePerson(
    int sourcePersonId,
    int targetPersonId, {
    int? expectedTargetVersion,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/site-admin/persons/$sourcePersonId/merge'),
          headers: _json,
          body: jsonEncode({
            'target_person_id': '$targetPersonId',
            'expected_target_version': ?expectedTargetVersion,
          }),
        )
        .timeout(const Duration(seconds: 15));
    final data = _client.decode(response);
    return data is Map<String, dynamic>
        ? (data['target_version'] as num?)?.toInt()
        : null;
  }

  Future<ContactPreferences> updatePreferences(
    int personId,
    ContactPreferences preferences,
  ) async {
    final response = await _client
        .put(
          _client.uri('/api/v1/site-admin/persons/$personId/preferences'),
          headers: _json,
          body: jsonEncode(preferences.toJson()),
        )
        .timeout(const Duration(seconds: 15));
    return ContactPreferences.fromJson(_client.decodeMap(response));
  }

  Future<List<DuplicateCandidate>> findDuplicates({
    String? fullName,
    String? email,
    String? phone,
    String? nationalId,
    int? excludePersonId,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/site-admin/persons/duplicate-check'),
          headers: _json,
          body: jsonEncode({
            'full_name': ?fullName,
            'email': ?email,
            'phone': ?phone,
            'national_id': ?nationalId,
            'exclude_person_id': ?excludePersonId,
          }),
        )
        .timeout(const Duration(seconds: 15));
    return _client
        .decodeList(response)
        .whereType<Map<String, dynamic>>()
        .map(DuplicateCandidate.fromJson)
        .toList();
  }

  Future<ImportReport> importCsv(String csv, {required bool dryRun}) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/site-admin/persons/import'),
          headers: _json,
          body: jsonEncode({'csv': csv, 'dry_run': dryRun}),
        )
        .timeout(const Duration(seconds: 120));
    return ImportReport.fromJson(_client.decodeMap(response));
  }
}
