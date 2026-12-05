import '../models/dues_models.dart';
import '../models/person_directory_models.dart';
import '../models/person_ref.dart';

/// Persistence boundary for the site resident directory.
abstract interface class ResidentsRepository {
  Future<List<HomeOwnerItem>> homeOwners(String siteId);

  Future<List<UnitResidentMember>> householdMembers(String unitId);

  Future<bool> addHouseholdMember({
    required String unitId,
    required String siteId,
    required PersonRef person,
    required String relationship,
  });

  Future<bool> updateHouseholdMember({
    required String unitId,
    required String siteId,
    required String residentId,
    required String fullName,
    required String phone,
    required String email,
    required String relationship,
  });

  Future<bool> deleteHouseholdMember({
    required String unitId,
    required String siteId,
    required String residentId,
  });

  Future<List<DuplicateCandidate>> findPossibleDuplicates({
    required String fullName,
    required String email,
    required String phone,
  });
}
