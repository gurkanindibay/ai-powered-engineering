import '../../data/datasources/person_directory_remote_datasource.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';

export 'package:sitepulse_domain/domain/models/person_directory_models.dart';

/// Legacy compatibility adapter forwarding to [PersonDirectoryRemoteDatasource].
class PersonDirectoryApi implements PersonDirectoryGateway {
  const PersonDirectoryApi();

  PersonDirectoryRemoteDatasource get _datasource =>
      PersonDirectoryRemoteDatasource();

  @override
  Future<DirectoryPage> directory({
    String query = '',
    String? role,
    String? login,
    int page = 1,
    int pageSize = 25,
  }) => _datasource.directory(
    query: query,
    role: role,
    login: login,
    page: page,
    pageSize: pageSize,
  );

  @override
  Future<PersonProfile> profile(int personId) => _datasource.profile(personId);

  @override
  Future<List<int>> exportCsv({
    String query = '',
    String? role,
    String? login,
  }) => _datasource.exportCsv(query: query, role: role, login: login);

  @override
  Future<String?> resendActivation(String unitId, {bool tenant = false}) =>
      _datasource.resendActivation(unitId, tenant: tenant);

  @override
  Future<String?> openLogin(int personId) => _datasource.openLogin(personId);

  @override
  Future<void> removeLogin(int personId) => _datasource.removeLogin(personId);

  @override
  Future<String?> setNationalId(int personId, String nationalId) =>
      _datasource.setNationalId(personId, nationalId);

  @override
  Future<int?> mergePerson(
    int sourcePersonId,
    int targetPersonId, {
    int? expectedTargetVersion,
  }) => _datasource.mergePerson(
    sourcePersonId,
    targetPersonId,
    expectedTargetVersion: expectedTargetVersion,
  );

  @override
  Future<ContactPreferences> updatePreferences(
    int personId,
    ContactPreferences preferences,
  ) => _datasource.updatePreferences(personId, preferences);

  @override
  Future<List<DuplicateCandidate>> findDuplicates({
    String? fullName,
    String? email,
    String? phone,
    String? nationalId,
    int? excludePersonId,
  }) => _datasource.findDuplicates(
    fullName: fullName,
    email: email,
    phone: phone,
    nationalId: nationalId,
    excludePersonId: excludePersonId,
  );

  @override
  Future<ImportReport> importCsv(String csv, {required bool dryRun}) =>
      _datasource.importCsv(csv, dryRun: dryRun);
}
