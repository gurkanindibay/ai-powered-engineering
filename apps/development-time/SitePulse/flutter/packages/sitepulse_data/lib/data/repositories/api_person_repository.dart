import 'dart:convert';

import 'package:sitepulse_domain/domain/models/person_ref.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import '../datasources/person_directory_remote_datasource.dart';
import '../datasources/sitepulse_api_client.dart';

/// Concrete [PersonRepository] and [PersonDirectoryGateway] backed by
/// [SitePulseApiClient] and [PersonDirectoryRemoteDatasource].
class ApiPersonRepository implements PersonRepository, PersonDirectoryGateway {
  final SitePulseApiClient _client;
  final PersonDirectoryRemoteDatasource _directory;

  ApiPersonRepository({
    SitePulseApiClient? client,
    PersonDirectoryRemoteDatasource? directory,
  }) : _client = client ?? SitePulseApiClient.shared,
       _directory =
           directory ??
           PersonDirectoryRemoteDatasource(
             client: client ?? SitePulseApiClient.shared,
           );

  static const _base = '/api/v1/site-admin/persons';
  static const _timeout = Duration(seconds: 15);
  static const _json = {'Content-Type': 'application/json'};

  static PersonSummary _summaryFromCard(Map<String, dynamic> card) {
    final roles = ((card['roles'] as List?) ?? const [])
        .map((role) => role.toString())
        .toList();
    final explicitRole = card['role']?.toString();
    return PersonSummary(
      personId: (card['person_id'] as num?)?.toInt() ?? 0,
      fullName: card['full_name']?.toString() ?? '',
      email: card['email']?.toString() ?? '',
      phone: card['phone']?.toString() ?? '',
      role: (explicitRole != null && explicitRole.isNotEmpty)
          ? explicitRole
          : (roles.firstOrNull ?? ''),
      ownedUnits: (card['owned_units'] as num?)?.toInt() ?? 0,
      occupiedUnits: (card['occupied_units'] as num?)?.toInt() ?? 0,
      login: PersonLogin.fromCode(card['login']?.toString()),
      version: (card['version'] as num?)?.toInt() ?? 0,
      allowedActions: ((card['allowed_actions'] as List?) ?? const [])
          .map((action) => action.toString())
          .toList(),
    );
  }

  @override
  Future<PersonSearchPage> search({
    String query = '',
    String? context,
    String? unitId,
    int page = 1,
    int pageSize = 50,
  }) async {
    final response = await _client
        .get(
          _client.uri('$_base/search', {
            if (query.trim().isNotEmpty) 'q': query.trim(),
            'context': ?context,
            'unit_id': ?unitId,
            'page': '$page',
            'limit': '$pageSize',
          }),
        )
        .timeout(_timeout);
    final data = _client.decode(response) as Map<String, dynamic>;
    final items = ((data['items'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((item) {
          final card = (item['card'] as Map<String, dynamic>?) ?? const {};
          final eligibility = item['eligibility'] as Map<String, dynamic>?;
          final roles = ((card['roles'] as List?) ?? const [])
              .map((role) => role.toString())
              .toList();
          return PersonSearchResult(
            person: _summaryFromCard(card),
            roles: roles,
            unitLabels: ((card['unit_labels'] as List?) ?? const [])
                .map((label) => label.toString())
                .toList(),
            allowed: eligibility?['allowed'] as bool? ?? true,
            eligibilityCode: eligibility?['code']?.toString(),
          );
        })
        .toList();
    return PersonSearchPage(
      items: items,
      total: (data['total'] as num?)?.toInt() ?? items.length,
      page: (data['page'] as num?)?.toInt() ?? page,
      pageSize: (data['page_size'] as num?)?.toInt() ?? pageSize,
    );
  }

  @override
  Future<List<DuplicateCandidate>> findDuplicates({
    String? fullName,
    String? email,
    String? phone,
    String? nationalId,
    int? excludePersonId,
  }) => _directory.findDuplicates(
    fullName: fullName,
    email: email,
    phone: phone,
    nationalId: nationalId,
    excludePersonId: excludePersonId,
  );

  @override
  Future<PersonSummary> create({
    required String fullName,
    String? phone,
    String? email,
    bool confirmDistinct = false,
  }) async {
    final response = await _client
        .post(
          _client.uri(_base),
          headers: _json,
          body: jsonEncode({
            'card': {
              'full_name': fullName,
              'phone': ?phone,
              'email': ?email,
            },
            'confirm_distinct': confirmDistinct,
          }),
        )
        .timeout(_timeout);
    final data = _client.decode(response) as Map<String, dynamic>;
    return _summaryFromCard((data['card'] as Map<String, dynamic>?) ?? data);
  }

  @override
  Future<PersonSummary> update(
    int personId, {
    required int version,
    required String fullName,
    String? phone,
    String? email,
  }) async {
    final response = await _client
        .patch(
          _client.uri('$_base/$personId'),
          headers: _json,
          body: jsonEncode({
            'version': version,
            'full_name': fullName,
            'phone': ?phone,
            'email': ?email,
          }),
        )
        .timeout(_timeout);
    final data = _client.decode(response) as Map<String, dynamic>;
    return _summaryFromCard((data['card'] as Map<String, dynamic>?) ?? data);
  }

  @override
  Future<PersonSummary?> getById(int personId) async {
    final response = await _client
        .get(_client.uri('$_base/$personId/card'))
        .timeout(_timeout);
    final data = _client.decode(response) as Map<String, dynamic>;
    final card = data['card'];
    return card is Map<String, dynamic> ? _summaryFromCard(card) : null;
  }

  @override
  PersonRef referenceFor(PersonSearchResult result) =>
      PersonRef.existing(result.person.personId);

  @override
  Future<DirectoryPage> directory({
    String query = '',
    String? role,
    String? login,
    int page = 1,
    int pageSize = 25,
  }) => _directory.directory(
    query: query,
    role: role,
    login: login,
    page: page,
    pageSize: pageSize,
  );

  @override
  Future<PersonProfile> profile(int personId) => _directory.profile(personId);

  @override
  Future<List<int>> exportCsv({
    String query = '',
    String? role,
    String? login,
  }) => _directory.exportCsv(query: query, role: role, login: login);

  @override
  Future<String?> resendActivation(String unitId, {bool tenant = false}) =>
      _directory.resendActivation(unitId, tenant: tenant);

  @override
  Future<String?> openLogin(int personId) => _directory.openLogin(personId);

  @override
  Future<void> removeLogin(int personId) => _directory.removeLogin(personId);

  @override
  Future<String?> setNationalId(int personId, String nationalId) =>
      _directory.setNationalId(personId, nationalId);

  @override
  Future<int?> mergePerson(
    int sourcePersonId,
    int targetPersonId, {
    int? expectedTargetVersion,
  }) => _directory.mergePerson(
    sourcePersonId,
    targetPersonId,
    expectedTargetVersion: expectedTargetVersion,
  );

  @override
  Future<ContactPreferences> updatePreferences(
    int personId,
    ContactPreferences preferences,
  ) => _directory.updatePreferences(personId, preferences);

  @override
  Future<ImportReport> importCsv(String csv, {required bool dryRun}) =>
      _directory.importCsv(csv, dryRun: dryRun);
}
