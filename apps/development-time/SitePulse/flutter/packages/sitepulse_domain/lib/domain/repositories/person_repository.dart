import '../models/person_directory_models.dart';
import 'package:sitepulse_domain/domain/models/person_ref.dart';
export '../models/person_directory_models.dart';

/// Search result metadata needed to explain role eligibility in a person picker.
class PersonSearchResult {
  final PersonSummary person;
  final List<String> roles;
  final List<String> unitLabels;
  final bool allowed;
  final String? eligibilityCode;

  const PersonSearchResult({
    required this.person,
    this.roles = const [],
    this.unitLabels = const [],
    this.allowed = true,
    this.eligibilityCode,
  });

  String get eligibilityMessage => switch (eligibilityCode) {
    'ALREADY_OWNER_OF_UNIT' => 'Bu kişi bu dairenin maliki.',
    'ALREADY_TENANT_OF_UNIT' => 'Bu kişi bu dairenin kiracısı.',
    'RELATIONSHIP_EXISTS' => 'Bu kişiyle ilişki zaten kayıtlı.',
    'OWNER_CANNOT_BE_TENANT' =>
      'Bu kişi bu dairenin maliki; kiracı olarak eklenemez.',
    'ALREADY_MEMBER_OF_UNIT' => 'Bu kişi bu dairenin hane üyesi.',
    'NOT_ON_UNIT' => 'Bu kişinin bu daireyle ilişkisi yok.',
    _ => 'Bu işlem için uygun değil.',
  };

  static String roleLabel(String role) => switch (role) {
    'OWNER' => 'Malik',
    'OCCUPANT_OWNER' => 'Malik (oturuyor)',
    'TENANT' => 'Kiracı',
    'MEMBER' => 'Hane üyesi',
    'PRIMARY_CONTACT' => 'İletişim kişisi',
    'HOME_OWNER' => 'Kat maliki',
    'HOME_RESIDENT' => 'Sakin',
    _ => role,
  };
}

/// One server page. Paging is explicit so callers can search beyond the first 100.
class PersonSearchPage {
  final List<PersonSearchResult> items;
  final int total;
  final int page;
  final int pageSize;

  const PersonSearchPage({
    required this.items,
    required this.total,
    required this.page,
    required this.pageSize,
  });

  bool get hasMore => page * pageSize < total;
}

/// Repository boundary for person search, duplicate checks and card writes.
abstract interface class PersonRepository {
  Future<PersonSearchPage> search({
    String query,
    String? context,
    String? unitId,
    int page,
    int pageSize,
  });

  Future<List<DuplicateCandidate>> findDuplicates({
    required String fullName,
    String? email,
    String? phone,
    int? excludePersonId,
  });

  Future<PersonSummary> create({
    required String fullName,
    String? phone,
    String? email,
    bool confirmDistinct,
  });

  Future<PersonSummary> update(
    int personId, {
    required int version,
    required String fullName,
    String? phone,
    String? email,
  });

  Future<PersonSummary?> getById(int personId);

  PersonRef referenceFor(PersonSearchResult result) =>
      PersonRef.existing(result.person.personId);
}

/// Repository boundary for site-admin person directory, profile, import, and merge actions.
abstract interface class PersonDirectoryGateway {
  Future<DirectoryPage> directory({
    String query = '',
    String? role,
    String? login,
    int page = 1,
    int pageSize = 25,
  });

  Future<PersonProfile> profile(int personId);

  Future<List<int>> exportCsv({
    String query = '',
    String? role,
    String? login,
  });

  Future<String?> resendActivation(String unitId, {bool tenant = false});

  Future<String?> openLogin(int personId);

  Future<void> removeLogin(int personId);

  Future<String?> setNationalId(int personId, String nationalId);

  Future<int?> mergePerson(
    int sourcePersonId,
    int targetPersonId, {
    int? expectedTargetVersion,
  });

  Future<ContactPreferences> updatePreferences(
    int personId,
    ContactPreferences preferences,
  );

  Future<List<DuplicateCandidate>> findDuplicates({
    String? fullName,
    String? email,
    String? phone,
    String? nationalId,
    int? excludePersonId,
  });

  Future<ImportReport> importCsv(String csv, {required bool dryRun});
}
