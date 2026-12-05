import 'package:flutter/foundation.dart';
import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/person_directory_models.dart';
import 'package:sitepulse_domain/domain/models/person_ref.dart';
import 'package:sitepulse_domain/domain/models/unit_state.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';
import 'package:sitepulse_data/logging/app_logger.dart';

/// Owns resident directory state and its repository-backed lookups.
class ResidentsController extends ChangeNotifier {
  ResidentsController({
    required ResidentsRepository repository,
    required this.isTestModeProvider,
    required this.canReadDirectoryProvider,
    required this.isManagerMyFlatOwnerProvider,
    required this.isSiteManagerProvider,
    required this.siteIdProvider,
    required this.activeUnitIdProvider,
    required this.fallbackUnitNumberProvider,
    required this.fallbackSiteIdProvider,
    required this.fallbackFlatsProvider,
    required this.requestIsCurrent,
  }) : _repository = repository;

  final ResidentsRepository _repository;
  final bool Function() isTestModeProvider;
  final bool Function() canReadDirectoryProvider;
  final bool Function() isManagerMyFlatOwnerProvider;
  final bool Function() isSiteManagerProvider;
  final String? Function() siteIdProvider;
  final String? Function() activeUnitIdProvider;
  final String? Function() fallbackUnitNumberProvider;
  final String? Function() fallbackSiteIdProvider;
  final List<FlatPaymentStatus> Function() fallbackFlatsProvider;
  final bool Function(int?) requestIsCurrent;

  List<HomeOwnerItem> homeOwners = [];
  List<UnitResidentMember> unitResidents = [];
  List<UnitResidentMember> managerResidents = [];
  bool isLoadingHomeOwners = false;
  Object? homeOwnersError;
  List<RegistrationRequestItem> pendingRegistrations = [];
  String? lastDeleteHomeOwnerError;
  final Map<String, List<OccupancyHistoryItem>> localOccupancyHistory = {};

  String resolveSiteId([String? siteId]) => _resolveSiteId(siteId);

  Future<OccupancyTransitionResult> applyOccupancyTransition({
    required String unitId,
    required OccupancyCommand command,
    int? personId,
    String? fullName,
    String? email,
    String? phone,
    int? ownerPersonId,
    PersonRef? person,
    String? notes,
  }) async {
    if (!isTestModeProvider()) {
      try {
        final result = await _repository.applyOccupancyTransition(
          unitId: unitId,
          siteId: _resolveSiteId(),
          command: command,
          personId: personId,
          fullName: fullName,
          email: email,
          phone: phone,
          ownerPersonId: ownerPersonId,
          person: person,
          notes: notes,
        );
        if (result.ok) await fetchHomeOwners(siteId: _resolveSiteId());
        return result;
      } catch (error) {
        AppLogger.warn(
          'Occupancy transition failed',
          tag: 'ResidentsController',
          error: error,
        );
        return const OccupancyTransitionResult.failure(
          'Sunucuya ulaşılamadı. Lütfen tekrar deneyin.',
        );
      }
    }
    final index = homeOwners.indexWhere((owner) => owner.unitId == unitId);
    if (index < 0)
      return const OccupancyTransitionResult.failure('Daire bulunamadı.');
    final owner = homeOwners[index];
    if (!owner.allows(command))
      return OccupancyTransitionResult.failure(
        '${command.label} bu dairenin mevcut durumunda yapılamaz.',
      );
    final today = DateTime.now().toIso8601String().split('T').first;
    final history = localOccupancyHistory.putIfAbsent(unitId, () => []);
    localOccupancyHistory[unitId] = history
        .map(
          (item) => item.isActive
              ? item.copyWith(isActive: false, endDate: today, notes: notes)
              : item,
        )
        .toList();
    homeOwners[index] = command == OccupancyCommand.moveOut
        ? owner.copyWith(
            occupancyStatus: 'VACANT',
            tenantFullName: null,
            tenantEmail: null,
            tenantPhone: null,
          )
        : command.opensOwnerSession
        ? owner.copyWith(
            occupancyStatus: 'OWNER_OCCUPIED',
            tenantFullName: null,
            tenantEmail: null,
            tenantPhone: null,
          )
        : owner.copyWith(
            occupancyStatus: 'TENANT_OCCUPIED',
            tenantFullName: fullName,
            tenantEmail: email,
            tenantPhone: phone,
          );
    notifyListeners();
    return const OccupancyTransitionResult.success();
  }

  Future<UnitOccupancyState?> fetchOccupancyState(String unitId) async {
    if (isTestModeProvider()) {
      final index = homeOwners.indexWhere((owner) => owner.unitId == unitId);
      return index < 0
          ? null
          : UnitOccupancyState.fromHomeOwner(homeOwners[index]);
    }
    try {
      return await _repository.occupancyState(
        unitId: unitId,
        siteId: _resolveSiteId(),
      );
    } catch (error) {
      AppLogger.warn(
        'Occupancy state fetch failed',
        tag: 'ResidentsController',
        error: error,
      );
      return null;
    }
  }

  Future<bool> moveOutResident(
    String unitId, {
    String? notes,
    required String endDate,
  }) async {
    if (!isTestModeProvider()) {
      try {
        final success = await _repository.moveOutResident(
          unitId: unitId,
          siteId: _resolveSiteId(),
          notes: notes,
          endDate: endDate,
        );
        if (success) await fetchHomeOwners(siteId: _resolveSiteId());
        return success;
      } catch (error) {
        AppLogger.warn(
          'Move-out failed',
          tag: 'ResidentsController',
          error: error,
        );
        return false;
      }
    }
    final index = homeOwners.indexWhere((owner) => owner.unitId == unitId);
    if (index < 0) return false;
    homeOwners[index] = homeOwners[index].copyWith(
      occupancyStatus: 'VACANT',
      tenantFullName: null,
      tenantEmail: null,
      tenantPhone: null,
    );
    final history = localOccupancyHistory[unitId];
    if (history != null)
      localOccupancyHistory[unitId] = history
          .map(
            (item) => item.isActive
                ? item.copyWith(isActive: false, endDate: endDate, notes: notes)
                : item,
          )
          .toList();
    notifyListeners();
    return true;
  }

  Future<bool> moveInResident(
    String unitId, {
    required String role,
    required String fullName,
    required String email,
    String? phone,
    String? notes,
    int? personId,
  }) async {
    if (!isTestModeProvider()) {
      try {
        final success = await _repository.moveInResident(
          unitId: unitId,
          siteId: _resolveSiteId(),
          role: role,
          fullName: fullName,
          email: email,
          phone: phone,
          notes: notes,
          personId: personId,
        );
        if (success) await fetchHomeOwners(siteId: _resolveSiteId());
        return success;
      } catch (error) {
        AppLogger.warn(
          'Move-in failed',
          tag: 'ResidentsController',
          error: error,
        );
        return false;
      }
    }
    final index = homeOwners.indexWhere((owner) => owner.unitId == unitId);
    if (index < 0) return false;
    final isTenant = role.toUpperCase() == 'TENANT';
    homeOwners[index] = homeOwners[index].copyWith(
      occupancyStatus: isTenant ? 'TENANT_OCCUPIED' : 'OWNER_OCCUPIED',
      tenantFullName: isTenant ? fullName : null,
      tenantEmail: isTenant ? email : null,
      tenantPhone: isTenant ? phone : null,
    );
    final today = DateTime.now().toIso8601String().split('T').first;
    final history = localOccupancyHistory.putIfAbsent(unitId, () => []);
    localOccupancyHistory[unitId] = history
        .map(
          (item) => item.isActive
              ? item.copyWith(isActive: false, endDate: today)
              : item,
        )
        .toList();
    var maxId = 0;
    for (final item in localOccupancyHistory.values.expand((items) => items)) {
      if (item.id > maxId) maxId = item.id;
    }
    localOccupancyHistory[unitId]!.insert(
      0,
      OccupancyHistoryItem(
        id: maxId + 1,
        unitId: int.tryParse(unitId.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0,
        personId: personId ?? 105,
        personName: fullName,
        personPhone: phone,
        personEmail: email,
        role: role,
        startDate: today,
        endDate: null,
        isActive: true,
        exitBalance: Decimal.zero,
        notes: notes,
        createdAt: DateTime.now(),
      ),
    );
    notifyListeners();
    return true;
  }

  Future<List<OccupancyHistoryItem>> fetchOccupancyHistory(
    String unitId,
  ) async {
    if (!isTestModeProvider()) {
      try {
        final items = await _repository.occupancyHistory(
          unitId: unitId,
          siteId: _resolveSiteId(),
        );
        if (items.isNotEmpty) return items;
      } catch (error) {
        AppLogger.warn(
          'Occupancy history fetch failed',
          tag: 'ResidentsController',
          error: error,
        );
      }
    }
    return localOccupancyHistory[unitId] ?? [];
  }

  Future<bool> setPrimaryResponsibleResident({
    required String unitId,
    required String residentName,
    required String role,
    String? phone,
    String? email,
    String? siteId,
    String? memberId,
    int? personId,
  }) async {
    final index = homeOwners.indexWhere((owner) => owner.unitId == unitId);
    if (index < 0) return false;
    var contact = PrimaryResponsibleContact(
      name: residentName,
      role: role,
      phone: phone,
      email: email,
      memberId: memberId,
    );
    if (!isTestModeProvider()) {
      try {
        final saved = await _repository.setPrimaryResponsibleResident(
          unitId: unitId,
          siteId: _resolveSiteId(siteId ?? homeOwners[index].siteId),
          residentName: residentName,
          role: role,
          memberId: memberId,
          personId: personId,
        );
        if (saved == null) return false;
        contact = saved;
      } catch (error) {
        AppLogger.warn(
          'Responsible contact save failed',
          tag: 'ResidentsController',
          error: error,
        );
        return false;
      }
    }
    final currentIndex = homeOwners.indexWhere(
      (owner) => owner.unitId == unitId,
    );
    if (currentIndex < 0) return false;
    homeOwners[currentIndex] = homeOwners[currentIndex]
        .copyWith(clearPrimaryResponsible: true)
        .copyWith(
          primaryResponsibleName: contact.name,
          primaryResponsibleRole: contact.role,
          primaryResponsiblePhone: contact.phone,
          primaryResponsibleEmail: contact.email,
          primaryResponsibleMemberId: contact.memberId,
        );
    notifyListeners();
    return true;
  }

  Future<bool> deleteHomeOwner({required String unitId, String? siteId}) async {
    lastDeleteHomeOwnerError = null;
    if (!isTestModeProvider()) {
      try {
        final result = await _repository.deleteHomeOwner(
          unitId: unitId,
          siteId: _resolveSiteId(siteId),
        );
        if (!result.deleted) {
          lastDeleteHomeOwnerError = result.error;
          return false;
        }
        await fetchHomeOwners(siteId: _resolveSiteId(siteId));
        return true;
      } catch (error) {
        AppLogger.warn(
          'Home owner deletion failed',
          tag: 'ResidentsController',
          error: error,
        );
        return false;
      }
    }
    homeOwners = homeOwners.where((owner) => owner.unitId != unitId).toList();
    notifyListeners();
    return true;
  }

  Future<void> fetchHouseholdMembers([String? unitId]) async {
    final effectiveUnitId = unitId ?? activeUnitIdProvider();
    if (effectiveUnitId == null ||
        effectiveUnitId.isEmpty ||
        isTestModeProvider()) {
      return;
    }
    try {
      final members = await _repository.householdMembers(effectiveUnitId);
      unitResidents = members;
      if (isManagerMyFlatOwnerProvider()) managerResidents = members;
      notifyListeners();
    } catch (error) {
      AppLogger.warn(
        'Fetch household members failed',
        tag: 'ResidentsController',
        error: error,
      );
    }
  }

  Future<void> fetchPendingRegistrations({
    String? siteId,
    int? requestGeneration,
  }) async {
    if (isTestModeProvider() || !isSiteManagerProvider()) return;
    if (!requestIsCurrent(requestGeneration)) return;
    try {
      final requests = await _repository.pendingRegistrations(siteId);
      if (!requestIsCurrent(requestGeneration)) return;
      pendingRegistrations = requests;
      notifyListeners();
    } catch (error) {
      if (!requestIsCurrent(requestGeneration)) return;
      AppLogger.warn(
        'Pending registration fetch failed',
        tag: 'ResidentsController',
        error: error,
      );
    }
  }

  String _resolveUnitId(String? unitId) =>
      unitId ?? activeUnitIdProvider() ?? fallbackUnitNumberProvider() ?? '1';

  String _resolveSiteId([String? siteId]) =>
      siteId ?? siteIdProvider() ?? fallbackSiteIdProvider() ?? '1';

  Future<bool> addHouseholdMember({
    String? unitId,
    required String fullName,
    required String phone,
    required String email,
    required String relationship,
    PersonRef? person,
  }) async {
    final effectiveUnitId = _resolveUnitId(unitId);
    final effectiveSiteId = _resolveSiteId();
    if (!isTestModeProvider()) {
      try {
        final created = await _repository.addHouseholdMember(
          unitId: effectiveUnitId,
          siteId: effectiveSiteId,
          person:
              person ??
              PersonRef.draft(
                fullName: fullName,
                phone: phone.isEmpty ? null : phone,
                email: email.isEmpty ? null : email,
                confirmDistinct: true,
              ),
          relationship: relationship,
        );
        if (!created) return false;
        await fetchHouseholdMembers(effectiveUnitId);
        await fetchHomeOwners(siteId: effectiveSiteId);
        notifyListeners();
        return true;
      } catch (error) {
        AppLogger.warn(
          'Add household member failed',
          tag: 'ResidentsController',
          error: error,
        );
        return false;
      }
    }

    var maxMemberId = 0;
    for (final member in unitResidents) {
      final parsed = int.tryParse(member.id);
      if (parsed != null && parsed > maxMemberId) maxMemberId = parsed;
    }
    final nextMemberId =
        '${maxMemberId > 0 ? maxMemberId + 1 : unitResidents.length + 1}';
    final member = UnitResidentMember(
      id: nextMemberId,
      fullName: fullName,
      relationship: relationship,
      phone: phone,
      email: email,
      isOwner: false,
    );
    unitResidents = [...unitResidents, member];
    if (isManagerMyFlatOwnerProvider()) {
      managerResidents = [...managerResidents, member];
    }
    _updateHomeOwnerMembers(effectiveUnitId, (members) => [...members, member]);
    notifyListeners();
    return true;
  }

  Future<bool> updateHouseholdMember({
    required String unitId,
    required String residentId,
    required String fullName,
    required String phone,
    required String email,
    required String relationship,
  }) async {
    final effectiveSiteId = _resolveSiteId();
    if (!isTestModeProvider()) {
      try {
        final updated = await _repository.updateHouseholdMember(
          unitId: unitId,
          siteId: effectiveSiteId,
          residentId: residentId,
          fullName: fullName,
          phone: phone,
          email: email,
          relationship: relationship,
        );
        if (!updated) return false;
        await fetchHouseholdMembers(unitId);
        await fetchHomeOwners(siteId: effectiveSiteId);
        notifyListeners();
        return true;
      } catch (error) {
        AppLogger.warn(
          'Update household member failed',
          tag: 'ResidentsController',
          error: error,
        );
        return false;
      }
    }

    UnitResidentMember update(UnitResidentMember member) =>
        member.id == residentId || member.fullName == residentId
        ? UnitResidentMember(
            id: member.id,
            fullName: fullName,
            relationship: relationship,
            phone: phone,
            email: email,
            isOwner: member.isOwner,
          )
        : member;
    unitResidents = unitResidents.map(update).toList();
    if (isManagerMyFlatOwnerProvider()) managerResidents = unitResidents;
    _updateHomeOwnerMembers(unitId, (members) => members.map(update).toList());
    notifyListeners();
    return true;
  }

  Future<bool> deleteHouseholdMember({
    String? unitId,
    required String residentId,
    String? siteId,
  }) async {
    final effectiveUnitId = _resolveUnitId(unitId);
    final effectiveSiteId = _resolveSiteId(siteId);
    if (!isTestModeProvider()) {
      try {
        final deleted = await _repository.deleteHouseholdMember(
          unitId: effectiveUnitId,
          siteId: effectiveSiteId,
          residentId: residentId,
        );
        if (!deleted) return false;
        await fetchHouseholdMembers(effectiveUnitId);
        await fetchHomeOwners(siteId: effectiveSiteId);
        notifyListeners();
        return true;
      } catch (error) {
        AppLogger.warn(
          'Delete household member failed',
          tag: 'ResidentsController',
          error: error,
        );
        return false;
      }
    }

    bool keep(UnitResidentMember member) =>
        member.id != residentId && member.fullName != residentId;
    unitResidents = unitResidents.where(keep).toList();
    if (isManagerMyFlatOwnerProvider()) {
      managerResidents = managerResidents.where(keep).toList();
    }
    _updateHomeOwnerMembers(
      effectiveUnitId,
      (members) => members.where(keep).toList(),
    );
    notifyListeners();
    return true;
  }

  void _updateHomeOwnerMembers(
    String unitId,
    List<UnitResidentMember> Function(List<UnitResidentMember>) update,
  ) {
    final index = homeOwners.indexWhere((owner) => owner.unitId == unitId);
    if (index < 0) return;
    final updated = List<HomeOwnerItem>.from(homeOwners);
    updated[index] = updated[index].copyWith(
      householdResidents: update(updated[index].householdResidents),
    );
    homeOwners = updated;
  }

  Future<List<DuplicateCandidate>> findPossibleDuplicates({
    required String fullName,
    required String email,
    required String phone,
  }) async {
    if (!isTestModeProvider()) {
      try {
        return await _repository.findPossibleDuplicates(
          fullName: fullName,
          email: email,
          phone: phone,
        );
      } catch (error) {
        AppLogger.warn(
          'Duplicate check did not reach the server',
          tag: 'ResidentsController',
          error: error,
        );
        return const [];
      }
    }

    String digits(String value) {
      final onlyDigits = value.replaceAll(RegExp(r'\D'), '');
      return onlyDigits.length >= 10
          ? onlyDigits.substring(onlyDigits.length - 10)
          : '';
    }

    String normalizedName(String value) =>
        (value.toLowerCase().split(RegExp(r'\s+'))..sort()).join(' ').trim();

    return [
      for (final item in homeOwners)
        if (_duplicateReasons(
          item,
          fullName: fullName,
          email: email,
          phone: phone,
          digits: digits,
          normalizedName: normalizedName,
        ).isNotEmpty)
          DuplicateCandidate(
            person: PersonSummary(
              personId: 0,
              fullName: item.ownerFullName,
              email: item.email,
              phone: item.phone,
              role: 'HOME_OWNER',
              ownedUnits: 1,
              occupiedUnits: item.isResident ? 1 : 0,
              login: PersonLogin.fromCode(
                item.activationStatus == null ? 'ACTIVE' : 'PENDING',
              ),
            ),
            reasons: _duplicateReasons(
              item,
              fullName: fullName,
              email: email,
              phone: phone,
              digits: digits,
              normalizedName: normalizedName,
            ),
          ),
    ];
  }

  List<String> _duplicateReasons(
    HomeOwnerItem item, {
    required String fullName,
    required String email,
    required String phone,
    required String Function(String) digits,
    required String Function(String) normalizedName,
  }) => [
    if (email.trim().isNotEmpty &&
        item.email.toLowerCase() == email.trim().toLowerCase())
      'SAME_EMAIL',
    if (digits(phone).isNotEmpty && digits(item.phone) == digits(phone))
      'SAME_PHONE',
    if (normalizedName(fullName).isNotEmpty &&
        normalizedName(item.ownerFullName) == normalizedName(fullName))
      'SIMILAR_NAME',
  ];

  void applyPersonUpdate(
    int personId, {
    required String fullName,
    required String phone,
    required String email,
  }) {
    var changed = false;
    homeOwners = [
      for (final item in homeOwners)
        () {
          final isOwner = item.ownerPersonId == personId;
          final isTenant = item.tenantPersonId == personId;
          final hasMember = item.householdResidents.any(
            (member) => member.personId == personId,
          );
          if (!isOwner && !isTenant && !hasMember) return item;
          changed = true;
          return item.copyWith(
            ownerFullName: isOwner ? fullName : null,
            email: isOwner ? email : null,
            phone: isOwner ? phone : null,
            tenantFullName: isTenant ? fullName : null,
            tenantEmail: isTenant ? email : null,
            tenantPhone: isTenant ? phone : null,
            householdResidents: hasMember
                ? [
                    for (final member in item.householdResidents)
                      member.personId == personId
                          ? member.copyWith(
                              fullName: fullName,
                              phone: phone,
                              email: email,
                            )
                          : member,
                  ]
                : null,
          );
        }(),
    ];
    if (changed) notifyListeners();
  }

  Future<void> fetchHomeOwners({String? siteId, int? requestGeneration}) async {
    final isTestMode = isTestModeProvider();
    if (!isTestMode && !canReadDirectoryProvider()) return;
    if (!requestIsCurrent(requestGeneration)) return;

    final effectiveSiteId =
        siteId ?? siteIdProvider() ?? fallbackSiteIdProvider() ?? '1';
    isLoadingHomeOwners = true;
    notifyListeners();

    if (!isTestMode) {
      try {
        final loadedHomeOwners = await _repository.homeOwners(effectiveSiteId);
        if (!requestIsCurrent(requestGeneration)) return;
        homeOwners = loadedHomeOwners;
        homeOwnersError = null;
      } catch (error) {
        if (!requestIsCurrent(requestGeneration)) return;
        AppLogger.warn(
          'Resident directory request failed',
          tag: 'ResidentsController',
          error: error,
        );
        homeOwnersError = error;
        isLoadingHomeOwners = false;
        notifyListeners();
        return;
      }
    }

    if (isTestMode && homeOwners.isEmpty) {
      homeOwners = _buildFallbackHomeOwners(effectiveSiteId);
    }
    isLoadingHomeOwners = false;
    notifyListeners();
  }

  List<HomeOwnerItem> _buildFallbackHomeOwners(String siteId) {
    final seenKeys = <String>{};
    final result = <HomeOwnerItem>[];
    for (final flat in fallbackFlatsProvider()) {
      final block = flat.block
          .toUpperCase()
          .replaceAll('BLOK', '')
          .replaceAll(RegExp(r'[^A-Z0-9]'), '')
          .trim();
      final key = '$block-${flat.unitNo}';
      if ((block.isNotEmpty && flat.unitNo > 0) && !seenKeys.add(key)) {
        continue;
      }
      result.add(
        HomeOwnerItem(
          unitId: flat.id,
          siteId: siteId,
          block: flat.block,
          unitNo: flat.unitNo,
          floor: ((flat.unitNo - 1) ~/ 4) + 1,
          ownerFullName: flat.residentName,
          email:
              '${flat.residentName.toLowerCase().replaceAll(' ', '.')}@example.com',
          phone: '0555 123 4567',
          landShare: '1/24',
          monthlyDues: flat.amountDue,
          houseType: flat.houseType,
          isResident: true,
          mustChangePassword: false,
          createdAt: DateTime.now(),
        ),
      );
    }
    return result;
  }
}
