import '../models/dues_models.dart';
import '../models/person_directory_models.dart';
import '../models/person_ref.dart';
import '../models/unit_state.dart';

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

  Future<OccupancyTransitionResult> applyOccupancyTransition({
    required String unitId,
    required String siteId,
    required OccupancyCommand command,
    int? personId,
    String? fullName,
    String? email,
    String? phone,
    int? ownerPersonId,
    PersonRef? person,
    String? notes,
  });

  Future<UnitOccupancyState?> occupancyState({
    required String unitId,
    required String siteId,
  });

  Future<bool> moveOutResident({
    required String unitId,
    required String siteId,
    String? notes,
    required String endDate,
  });

  Future<bool> moveInResident({
    required String unitId,
    required String siteId,
    required String role,
    required String fullName,
    required String email,
    String? phone,
    String? notes,
    int? personId,
  });

  Future<List<OccupancyHistoryItem>> occupancyHistory({
    required String unitId,
    required String siteId,
  });
}
