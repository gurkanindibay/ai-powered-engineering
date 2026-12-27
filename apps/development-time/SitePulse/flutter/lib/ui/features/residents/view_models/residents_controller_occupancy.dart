part of 'residents_controller.dart';

extension ResidentsOccupancyController on ResidentsController {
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
    String? effectiveDate,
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
          effectiveDate: effectiveDate,
        );
        if (result.ok) await fetchHomeOwners(siteId: _knownSiteId());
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
    publishChanges();
    return const OccupancyTransitionResult.success();
  }

  Future<UnitOccupancyState?> fetchOccupancyState(String unitId) async {
    if (isTestModeProvider()) {
      final index = homeOwners.indexWhere((owner) => owner.unitId == unitId);
      return index < 0
          ? null
          : UnitOccupancyState.fromHomeOwner(homeOwners[index], today: DateTime.now());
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

  Future<OccupancyTransitionResult> moveOutResident(
    String unitId, {
    String? notes,
    required String endDate,
  }) async {
    if (!isTestModeProvider()) {
      try {
        final result = await _repository.moveOutResident(
          unitId: unitId,
          siteId: _resolveSiteId(),
          notes: notes,
          endDate: endDate,
        );
        if (result.ok) await fetchHomeOwners(siteId: _knownSiteId());
        return result;
      } catch (error) {
        AppLogger.warn(
          'Move-out failed',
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
    publishChanges();
    return const OccupancyTransitionResult.success();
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
        if (success) await fetchHomeOwners(siteId: _knownSiteId());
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
    publishChanges();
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
}
