import 'package:decimal/decimal.dart';

import '../models/dues_models.dart';
import '../models/household_relationship.dart';
import '../models/person_directory_models.dart';
import '../models/person_ref.dart';
import '../models/unit_state.dart';

class PrimaryResponsibleContact {
  const PrimaryResponsibleContact({
    required this.name,
    required this.role,
    this.phone,
    this.email,
    this.memberId,
  });

  final String name;
  final String role;
  final String? phone;
  final String? email;
  final String? memberId;
}

class HomeOwnerDeleteResult {
  const HomeOwnerDeleteResult({required this.deleted, this.error});

  final bool deleted;
  final String? error;
}

class RegistrationApprovalResult {
  const RegistrationApprovalResult({
    required this.approved,
    this.temporaryPassword,
  });

  final bool approved;
  final String? temporaryPassword;
}

class ResidentInviteLink {
  const ResidentInviteLink({
    required this.url,
    required this.token,
    required this.scopeName,
    required this.securityNotice,
    this.expiresAt,
    this.siteName = '',
  });

  final String url;
  final String siteName;
  final String token;
  final String scopeName;
  final String securityNotice;
  final DateTime? expiresAt;
}

/// Persistence boundary for the site resident directory.
abstract interface class ResidentsRepository {
  Future<List<HomeOwnerItem>> homeOwners(String siteId);

  Future<List<RegistrationRequestItem>> pendingRegistrations(String? siteId);

  /// Approved and rejected requests of the site, newest decision first.
  Future<List<RegistrationDecisionItem>> registrationHistory(String? siteId);

  /// Rejects a pending registration; [reason] is the optional note the manager
  /// entered and is persisted with the rejected request.
  Future<bool> rejectRegistration(String requestId, {String? reason});

  /// Throws when the server refuses approval, leaving the request pending.
  Future<RegistrationApprovalResult> approveRegistration(
    String requestId, {
    String? effectiveDate,
  });

  Future<ResidentInviteLink> unitInviteLink(String unitId);

  Future<ResidentInviteLink> siteInviteLink(String siteId);

  Future<Map<String, dynamic>> transferUnitOwnership({
    required String unitId,
    required String siteId,
    required String newOwnerName,
    String? newOwnerPhone,
    String? newOwnerEmail,
    String? notes,
    required bool newOwnerMovesIn,
    int? newOwnerPersonId,
    String? sellerPaysOverrideReason,
    DateTime? transferDate,
  });

  Future<HomeOwnerItem> registerHomeOwner({
    required String siteId,
    required String block,
    required int unitNo,
    String? houseType,
    required bool isResident,
    required String role,
    PersonRef? owner,
    PersonRef? tenant,
    List<RegistrationMember> members,
    String? ownerName,
    String? email,
    String? phone,
    String? tenantFullName,
    String? tenantEmail,
    String? tenantPhone,
    int? landShare,
    Decimal? monthlyDues,
  });

  Future<List<String>> updateHomeOwner({
    required String unitId,
    required String siteId,
    String? fullName,
    String? email,
    String? phone,
    String? tenantFullName,
    String? tenantEmail,
    String? tenantPhone,
    bool? removeTenant,
    String? houseType,
    Decimal? monthlyDues,
    String? landShare,
    bool? isResident,
  });

  Future<List<UnitResidentMember>> householdMembers(String unitId);

  /// The current tenant of the caller's own flat, or null when it has none.
  Future<UnitTenant?> unitTenant(String unitId);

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
    String? effectiveDate,
  });

  Future<UnitOccupancyState?> occupancyState({
    required String unitId,
    required String siteId,
  });

  Future<OccupancyTransitionResult> moveOutResident({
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

  Future<PrimaryResponsibleContact?> setPrimaryResponsibleResident({
    required String unitId,
    required String siteId,
    required String residentName,
    required String role,
    String? memberId,
    int? personId,
  });

  Future<HomeOwnerDeleteResult> deleteHomeOwner({
    required String unitId,
    required String siteId,
  });

  /// Requests contact access for [siteId] (optionally scoped to [unitId]) by
  /// notifying active site managers.
  Future<void> requestContactAccess({
    required String siteId,
    required String reason,
    String? unitId,
  });
}
