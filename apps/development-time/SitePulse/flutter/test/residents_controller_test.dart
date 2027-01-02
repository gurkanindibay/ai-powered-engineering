import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse/ui/features/residents/view_models/residents_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/household_relationship.dart';
import 'package:sitepulse_domain/domain/models/person_directory_models.dart';
import 'package:sitepulse_domain/domain/models/person_ref.dart';
import 'package:sitepulse_domain/domain/models/unit_state.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

class _FakeResidentsRepository implements ResidentsRepository {
  @override
  Future<List<RegistrationDecisionItem>> registrationHistory(
    String? siteId,
  ) async => const [];

  @override
  Future<UnitTenant?> unitTenant(String unitId) async => null;

  @override
  Future<void> requestContactAccess({
    required String siteId,
    required String reason,
    String? unitId,
  }) async {}

  List<HomeOwnerItem> directory = [];
  String? requestedSiteId;
  List<UnitResidentMember> household = [];
  String? requestedUnitId;
  List<RegistrationRequestItem> registrationQueue = [];
  String? requestedRegistrationSiteId;
  bool rejectResult = true;
  Object? rejectError;
  String? rejectedRequestId;
  String? rejectedReason;
  String? transferUnitId;
  String? transferSiteId;
  DateTime? transferDate;
  int? transferPersonId;
  String? registeredSiteId;
  String? registeredBlock;
  Decimal? registeredDues;
  HomeOwnerDeleteResult deleteResult = const HomeOwnerDeleteResult(
    deleted: true,
  );
  String? deletedUnitId;
  String? deleteSiteId;

  @override
  Future<List<HomeOwnerItem>> homeOwners(String siteId) async {
    requestedSiteId = siteId;
    return directory;
  }

  @override
  Future<List<RegistrationRequestItem>> pendingRegistrations(
    String? siteId,
  ) async {
    requestedRegistrationSiteId = siteId;
    return registrationQueue;
  }

  @override
  Future<bool> rejectRegistration(String requestId, {String? reason}) async {
    rejectedRequestId = requestId;
    rejectedReason = reason;
    if (rejectError != null) throw rejectError!;
    return rejectResult;
  }

  @override
  Future<RegistrationApprovalResult> approveRegistration(
    String requestId, {
    String? effectiveDate,
  }) async => const RegistrationApprovalResult(
    approved: true,
    temporaryPassword: 'temporary-password',
  );

  @override
  Future<ResidentInviteLink> unitInviteLink(String unitId) async =>
      ResidentInviteLink(
        url: 'https://example.com/unit',
        token: 'unit-token',
        scopeName: 'A D:1',
        securityNotice: 'Unit access only',
        expiresAt: DateTime(2026, 12, 31),
      );

  @override
  Future<ResidentInviteLink> siteInviteLink(String siteId) async =>
      const ResidentInviteLink(
        url: 'https://example.com/site',
        token: 'site-token',
        scopeName: 'Site A',
        securityNotice: 'Register for Site A',
      );

  @override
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
  }) async {
    this.transferDate = transferDate;
    transferUnitId = unitId;
    transferSiteId = siteId;
    transferPersonId = newOwnerPersonId;
    return {'success': true, 'new_owner_name': newOwnerName};
  }

  @override
  Future<HomeOwnerItem> registerHomeOwner({
    required String siteId,
    required String block,
    required int unitNo,
    String? houseType,
    required bool isResident,
    required String role,
    PersonRef? owner,
    PersonRef? tenant,
    List<RegistrationMember> members = const [],
    String? ownerName,
    String? email,
    String? phone,
    String? tenantFullName,
    String? tenantEmail,
    String? tenantPhone,
    int? landShare,
    Decimal? monthlyDues,
  }) async {
    registeredSiteId = siteId;
    registeredBlock = block;
    registeredDues = monthlyDues;
    return _homeOwner(block: block, unitNo: unitNo);
  }

  @override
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
  }) async => const [];

  @override
  Future<List<UnitResidentMember>> householdMembers(String unitId) async {
    requestedUnitId = unitId;
    return household;
  }

  @override
  Future<bool> addHouseholdMember({
    required String unitId,
    required String siteId,
    required PersonRef person,
    required String relationship,
  }) async => true;

  @override
  Future<bool> updateHouseholdMember({
    required String unitId,
    required String siteId,
    required String residentId,
    required String fullName,
    required String phone,
    required String email,
    required String relationship,
  }) async => true;

  @override
  Future<bool> deleteHouseholdMember({
    required String unitId,
    required String siteId,
    required String residentId,
  }) async => true;

  @override
  Future<List<DuplicateCandidate>> findPossibleDuplicates({
    required String fullName,
    required String email,
    required String phone,
  }) async => const [];

  @override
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
  }) async => const OccupancyTransitionResult.success();

  @override
  Future<UnitOccupancyState?> occupancyState({
    required String unitId,
    required String siteId,
  }) async => null;

  @override
  Future<OccupancyTransitionResult> moveOutResident({
    required String unitId,
    required String siteId,
    String? notes,
    required String endDate,
  }) async => const OccupancyTransitionResult.success();

  @override
  Future<bool> moveInResident({
    required String unitId,
    required String siteId,
    required String role,
    required String fullName,
    required String email,
    String? phone,
    String? notes,
    int? personId,
  }) async => true;

  @override
  Future<List<OccupancyHistoryItem>> occupancyHistory({
    required String unitId,
    required String siteId,
  }) async => const [];

  @override
  Future<PrimaryResponsibleContact?> setPrimaryResponsibleResident({
    required String unitId,
    required String siteId,
    required String residentName,
    required String role,
    String? memberId,
    int? personId,
  }) async => PrimaryResponsibleContact(
    name: residentName,
    role: role,
    memberId: memberId,
  );

  @override
  Future<HomeOwnerDeleteResult> deleteHomeOwner({
    required String unitId,
    required String siteId,
  }) async {
    deletedUnitId = unitId;
    deleteSiteId = siteId;
    return deleteResult;
  }
}

HomeOwnerItem _homeOwner({String block = 'A', int unitNo = 1}) => HomeOwnerItem(
  unitId: '$block-$unitNo',
  siteId: 'site-1',
  block: block,
  unitNo: unitNo,
  floor: 1,
  ownerFullName: 'Ada Lovelace',
  email: 'ada@example.com',
  phone: '0555 123 4567',
  landShare: '1/24',
  monthlyDues: Decimal.zero,
  isResident: true,
  mustChangePassword: false,
  createdAt: DateTime(2026),
);

void main() {
  // covers: SC-12-02-10
  test('a vacant flat names its owner as the responsible party', () {
    final vacant = _homeOwner().copyWith(occupancyStatus: 'VACANT');

    expect(vacant.isVacant, isTrue);
    expect(vacant.activeResponsibleResidentName, 'Ada Lovelace');
    expect(vacant.activeResponsibleRoleLabel, 'Kat Maliki (Aktif Sorumlu)');
  });

  test('loads the site directory through its repository', () async {
    final repository = _FakeResidentsRepository()..directory = [_homeOwner()];
    final controller = ResidentsController(
      repository: repository,
      isTestModeProvider: () => false,
      canReadDirectoryProvider: () => true,
      isManagerMyFlatOwnerProvider: () => false,
      isSiteManagerProvider: () => true,
      siteIdProvider: () => 'site-current',
      activeUnitIdProvider: () => null,
      fallbackUnitNumberProvider: () => null,
      fallbackSiteIdProvider: () => null,
      fallbackFlatsProvider: () => const [],
      requestIsCurrent: (_) => true,
    );
    addTearDown(controller.dispose);

    await controller.fetchHomeOwners();

    expect(repository.requestedSiteId, 'site-current');
    expect(controller.homeOwners.single.ownerFullName, 'Ada Lovelace');
    expect(controller.isLoadingHomeOwners, isFalse);
    expect(controller.homeOwnersError, isNull);
  });

  test(
    'finds test-mode duplicates by normalized email, phone and name',
    () async {
      final controller = ResidentsController(
        repository: _FakeResidentsRepository()..directory = [_homeOwner()],
        isTestModeProvider: () => true,
        canReadDirectoryProvider: () => true,
        isManagerMyFlatOwnerProvider: () => false,
        isSiteManagerProvider: () => true,
        siteIdProvider: () => null,
        activeUnitIdProvider: () => null,
        fallbackUnitNumberProvider: () => null,
        fallbackSiteIdProvider: () => 'site-1',
        fallbackFlatsProvider: () => const [],
        requestIsCurrent: (_) => true,
      )..homeOwners = [_homeOwner()];
      addTearDown(controller.dispose);

      final duplicates = await controller.findPossibleDuplicates(
        fullName: 'Lovelace Ada',
        email: 'ADA@example.com',
        phone: '+90 555 123 4567',
      );

      expect(duplicates.single.reasons, [
        'SAME_EMAIL',
        'SAME_PHONE',
        'SIMILAR_NAME',
      ]);
    },
  );

  test('fetches household members into the active unit state', () async {
    final repository = _FakeResidentsRepository()
      ..household = const [
        UnitResidentMember(
          id: 'member-1',
          fullName: 'Grace Hopper',
          relationship: 'RELATIVE',
        ),
      ];
    final controller = ResidentsController(
      repository: repository,
      isTestModeProvider: () => false,
      canReadDirectoryProvider: () => false,
      isManagerMyFlatOwnerProvider: () => true,
      isSiteManagerProvider: () => true,
      siteIdProvider: () => null,
      activeUnitIdProvider: () => 'unit-7',
      fallbackUnitNumberProvider: () => null,
      fallbackSiteIdProvider: () => 'site-1',
      fallbackFlatsProvider: () => const [],
      requestIsCurrent: (_) => true,
    );
    addTearDown(controller.dispose);

    await controller.fetchHouseholdMembers();

    expect(repository.requestedUnitId, 'unit-7');
    expect(controller.unitResidents.single.fullName, 'Grace Hopper');
    expect(controller.managerResidents, controller.unitResidents);
  });

  test('adds, edits and deletes household members in test mode', () async {
    final existingMember = const UnitResidentMember(
      id: 'member-1',
      fullName: 'Grace Hopper',
      relationship: 'RELATIVE',
    );
    final controller =
        ResidentsController(
            repository: _FakeResidentsRepository(),
            isTestModeProvider: () => true,
            canReadDirectoryProvider: () => false,
            isManagerMyFlatOwnerProvider: () => true,
            isSiteManagerProvider: () => true,
            siteIdProvider: () => null,
            activeUnitIdProvider: () => 'unit-7',
            fallbackUnitNumberProvider: () => null,
            fallbackSiteIdProvider: () => 'site-1',
            fallbackFlatsProvider: () => const [],
            requestIsCurrent: (_) => true,
          )
          ..unitResidents = [existingMember]
          ..managerResidents = [existingMember];
    addTearDown(controller.dispose);

    expect(
      await controller.updateHouseholdMember(
        unitId: 'unit-7',
        residentId: 'member-1',
        fullName: 'Grace Brewster',
        phone: '555-0001',
        email: 'grace@example.com',
        relationship: 'SPOUSE',
      ),
      isTrue,
    );
    expect(controller.unitResidents.single.fullName, 'Grace Brewster');
    expect(controller.managerResidents.single.relationship, 'SPOUSE');

    expect(
      await controller.addHouseholdMember(
        fullName: 'Ada Lovelace',
        phone: '555-0002',
        email: 'ada@example.com',
        relationship: 'CHILD',
      ),
      isTrue,
    );
    expect(controller.unitResidents, hasLength(2));

    expect(
      await controller.deleteHouseholdMember(
        residentId: 'member-1',
        unitId: 'unit-7',
      ),
      isTrue,
    );
    expect(controller.unitResidents.single.fullName, 'Ada Lovelace');
    expect(controller.managerResidents, controller.unitResidents);
  });

  test('sets the primary contact without changing the occupant', () async {
    final unit = _homeOwner().copyWith(tenantFullName: 'Tenant Contact');
    final controller = ResidentsController(
      repository: _FakeResidentsRepository(),
      isTestModeProvider: () => true,
      canReadDirectoryProvider: () => false,
      isManagerMyFlatOwnerProvider: () => false,
      isSiteManagerProvider: () => true,
      siteIdProvider: () => null,
      activeUnitIdProvider: () => null,
      fallbackUnitNumberProvider: () => null,
      fallbackSiteIdProvider: () => 'site-1',
      fallbackFlatsProvider: () => const [],
      requestIsCurrent: (_) => true,
    )..homeOwners = [unit];
    addTearDown(controller.dispose);

    expect(
      await controller.setPrimaryResponsibleResident(
        unitId: unit.unitId,
        residentName: unit.ownerFullName,
        role: 'OWNER',
        phone: unit.phone,
        email: unit.email,
      ),
      isTrue,
    );
    expect(
      controller.homeOwners.single.activeResponsibleResidentName,
      unit.ownerFullName,
    );
    expect(controller.homeOwners.single.tenantFullName, 'Tenant Contact');
  });

  test('keeps the homeowner when repository deletion is refused', () async {
    final repository = _FakeResidentsRepository()
      ..directory = [_homeOwner()]
      ..deleteResult = const HomeOwnerDeleteResult(
        deleted: false,
        error: 'Unit has financial history',
      );
    final controller = ResidentsController(
      repository: repository,
      isTestModeProvider: () => false,
      canReadDirectoryProvider: () => false,
      isManagerMyFlatOwnerProvider: () => false,
      isSiteManagerProvider: () => true,
      siteIdProvider: () => null,
      activeUnitIdProvider: () => null,
      fallbackUnitNumberProvider: () => null,
      fallbackSiteIdProvider: () => 'site-1',
      fallbackFlatsProvider: () => const [],
      requestIsCurrent: (_) => true,
    )..homeOwners = repository.directory;
    addTearDown(controller.dispose);

    expect(await controller.deleteHomeOwner(unitId: 'A-1'), isFalse);
    expect(repository.deletedUnitId, 'A-1');
    expect(repository.deleteSiteId, 'site-1');
    expect(controller.homeOwners.single.unitId, 'A-1');
    expect(controller.lastDeleteHomeOwnerError, 'Unit has financial history');
  });

  test('loads pending registrations through the resident repository', () async {
    final registration = RegistrationRequestItem(
      id: 'request-1',
      block: 'A',
      unitNo: 7,
      floor: 2,
      fullName: 'Katherine Johnson',
      email: 'katherine@example.com',
      phone: '555-0100',
      isResident: true,
      duesAmount: Decimal.zero,
      timeAgoStr: 'just now',
    );
    final repository = _FakeResidentsRepository()
      ..registrationQueue = [registration];
    final controller = ResidentsController(
      repository: repository,
      isTestModeProvider: () => false,
      canReadDirectoryProvider: () => false,
      isManagerMyFlatOwnerProvider: () => false,
      isSiteManagerProvider: () => true,
      siteIdProvider: () => 'site-7',
      activeUnitIdProvider: () => null,
      fallbackUnitNumberProvider: () => null,
      fallbackSiteIdProvider: () => null,
      fallbackFlatsProvider: () => const [],
      requestIsCurrent: (_) => true,
    );
    addTearDown(controller.dispose);

    await controller.fetchPendingRegistrations(
      siteId: 'site-7',
      requestGeneration: 3,
    );

    expect(repository.requestedRegistrationSiteId, 'site-7');
    expect(controller.pendingRegistrations.single.id, 'request-1');
    final approved = await controller.approveRegistration('request-1');
    expect(approved?.temporaryPassword, 'temporary-password');
    expect(controller.pendingRegistrations, isEmpty);
  });

  test(
    'removes a rejected registration only after repository success',
    () async {
      final registration = RegistrationRequestItem(
        id: 'request-2',
        block: 'B',
        unitNo: 3,
        floor: 1,
        fullName: 'Dorothy Vaughan',
        email: 'dorothy@example.com',
        phone: '555-0200',
        isResident: true,
        duesAmount: Decimal.zero,
        timeAgoStr: 'just now',
      );
      final repository = _FakeResidentsRepository()..rejectResult = false;
      final controller = ResidentsController(
        repository: repository,
        isTestModeProvider: () => false,
        canReadDirectoryProvider: () => false,
        isManagerMyFlatOwnerProvider: () => false,
        isSiteManagerProvider: () => true,
        siteIdProvider: () => null,
        activeUnitIdProvider: () => null,
        fallbackUnitNumberProvider: () => null,
        fallbackSiteIdProvider: () => null,
        fallbackFlatsProvider: () => const [],
        requestIsCurrent: (_) => true,
      )..pendingRegistrations = [registration];
      addTearDown(controller.dispose);

      final refused = await controller.rejectRegistration(registration.id);

      expect(refused.rejected, isFalse);
      expect(repository.rejectedRequestId, registration.id);
      expect(controller.pendingRegistrations.single.id, registration.id);

      repository.rejectResult = true;
      final accepted = await controller.rejectRegistration(
        registration.id,
        reason: 'Not a resident',
      );
      expect(accepted.rejected, isTrue);
      expect(repository.rejectedReason, 'Not a resident');
      expect(controller.pendingRegistrations, isEmpty);
    },
  );

  // covers: SC-04-06-02
  test('surfaces a rejection validation error and keeps the request', () async {
    final registration = RegistrationRequestItem(
      id: 'request-3',
      block: 'B',
      unitNo: 4,
      floor: 1,
      fullName: 'Mary Jackson',
      email: 'mary@example.com',
      phone: '555-0300',
      isResident: true,
      duesAmount: Decimal.zero,
      timeAgoStr: 'just now',
    );
    final repository = _FakeResidentsRepository()
      ..rejectError = const ApiException(
        message: 'Rejection reason is too long',
        statusCode: 400,
      );
    final controller = ResidentsController(
      repository: repository,
      isTestModeProvider: () => false,
      canReadDirectoryProvider: () => false,
      isManagerMyFlatOwnerProvider: () => false,
      isSiteManagerProvider: () => true,
      siteIdProvider: () => null,
      activeUnitIdProvider: () => null,
      fallbackUnitNumberProvider: () => null,
      fallbackSiteIdProvider: () => null,
      fallbackFlatsProvider: () => const [],
      requestIsCurrent: (_) => true,
    )..pendingRegistrations = [registration];
    addTearDown(controller.dispose);

    final result = await controller.rejectRegistration(
      registration.id,
      reason: 'x',
    );

    expect(result.rejected, isFalse);
    expect(result.error, isNotEmpty);
    expect(controller.pendingRegistrations.single.id, registration.id);
  });

  test(
    'stores unit and site invite links returned by the repository',
    () async {
      final controller = ResidentsController(
        repository: _FakeResidentsRepository(),
        isTestModeProvider: () => false,
        canReadDirectoryProvider: () => false,
        isManagerMyFlatOwnerProvider: () => false,
        isSiteManagerProvider: () => true,
        siteIdProvider: () => 'site-1',
        activeUnitIdProvider: () => 'unit-1',
        fallbackUnitNumberProvider: () => null,
        fallbackSiteIdProvider: () => null,
        fallbackFlatsProvider: () => const [],
        requestIsCurrent: (_) => true,
      );
      addTearDown(controller.dispose);

      expect(
        await controller.generateUnitInviteLink(
          unitId: 'unit-1',
          unitLabel: 'A D:1',
        ),
        isTrue,
      );
      expect(controller.unitInviteInfo?.unitLabel, 'A D:1');
      expect(controller.unitInviteInfo?.token, 'unit-token');

      var notifications = 0;
      controller.addListener(() => notifications++);
      final directInvite = await controller.createSiteInviteInfo();
      expect(directInvite?.unitLabel, 'Site A');
      expect(notifications, 0);
      expect(await controller.generateSiteInviteLink(), isTrue);
      expect(controller.unitInviteInfo?.unitLabel, 'Site A');
      expect(controller.unitInviteInfo?.title, 'Site Sakinlerini Davet Et');

      // covers: SC-04-02-07
      controller.addListener(() {
        if (controller.unitInviteInfo != null) controller.clearInviteInfo();
      });
      expect(await controller.generateSiteInviteLink(), isTrue);
      expect(controller.inviteErrorMessage, isNull);
    },
  );

  test('transfers ownership through the resident repository', () async {
    final repository = _FakeResidentsRepository();
    final controller = ResidentsController(
      repository: repository,
      isTestModeProvider: () => false,
      canReadDirectoryProvider: () => false,
      isManagerMyFlatOwnerProvider: () => false,
      isSiteManagerProvider: () => true,
      siteIdProvider: () => null,
      activeUnitIdProvider: () => null,
      fallbackUnitNumberProvider: () => null,
      fallbackSiteIdProvider: () => null,
      fallbackFlatsProvider: () => const [],
      requestIsCurrent: (_) => true,
    );
    addTearDown(controller.dispose);

    final result = await controller.transferUnitOwnership(
      unitId: 'A-1',
      siteId: 'site-4',
      newOwnerName: 'Ada Lovelace',
      newOwnerMovesIn: true,
      newOwner: const PersonRef.existing(42),
      transferDate: DateTime(2026, 12, 20),
    );

    expect(result['success'], isTrue);
    expect(repository.transferUnitId, 'A-1');
    expect(repository.transferSiteId, 'site-4');
    expect(repository.transferPersonId, 42);
    expect(repository.transferDate, DateTime(2026, 12, 20));
  });

  test('registers a homeowner through the resident repository', () async {
    final repository = _FakeResidentsRepository();
    final controller = ResidentsController(
      repository: repository,
      isTestModeProvider: () => false,
      canReadDirectoryProvider: () => false,
      isManagerMyFlatOwnerProvider: () => false,
      isSiteManagerProvider: () => true,
      siteIdProvider: () => 'site-1',
      activeUnitIdProvider: () => null,
      fallbackUnitNumberProvider: () => null,
      fallbackSiteIdProvider: () => null,
      fallbackFlatsProvider: () => const [],
      requestIsCurrent: (_) => true,
    );
    addTearDown(controller.dispose);

    final result = await controller.registerHomeOwner(
      siteId: 'site-1',
      block: 'A',
      unitNo: 8,
      houseType: '2+1',
      isResident: true,
      role: 'OWNER',
      ownerName: 'Grace Hopper',
      monthlyDues: Decimal.parse('1200.00'),
    );

    expect(result.unitNo, 8);
    expect(repository.registeredSiteId, 'site-1');
    expect(repository.registeredBlock, 'A');
    expect(repository.registeredDues, Decimal.parse('1200.00'));
  });

  test('does not request the directory when no site is attached (real backend)', () async {
    final repository = _FakeResidentsRepository();
    final controller = ResidentsController(
      repository: repository,
      isTestModeProvider: () => false,
      canReadDirectoryProvider: () => true,
      isManagerMyFlatOwnerProvider: () => false,
      isSiteManagerProvider: () => true,
      siteIdProvider: () => null,
      activeUnitIdProvider: () => null,
      fallbackUnitNumberProvider: () => null,
      fallbackSiteIdProvider: () => null,
      fallbackFlatsProvider: () => const [],
      requestIsCurrent: (_) => true,
    );
    addTearDown(controller.dispose);

    await controller.fetchHomeOwners();

    expect(repository.requestedSiteId, isNull);
    expect(controller.isLoadingHomeOwners, isFalse);

    await controller.fetchHomeOwners(siteId: 'site-7');
    expect(repository.requestedSiteId, 'site-7');
  });
}
