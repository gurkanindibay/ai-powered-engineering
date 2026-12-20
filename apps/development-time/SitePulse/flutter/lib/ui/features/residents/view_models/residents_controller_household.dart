part of 'residents_controller.dart';

extension ResidentsHouseholdController on ResidentsController {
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
    final refetchSiteId = _knownSiteId();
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
        await fetchHomeOwners(siteId: refetchSiteId);
        publishChanges();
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
    publishChanges();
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
    final refetchSiteId = _knownSiteId();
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
        await fetchHomeOwners(siteId: refetchSiteId);
        publishChanges();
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
    publishChanges();
    return true;
  }

  Future<bool> deleteHouseholdMember({
    String? unitId,
    required String residentId,
    String? siteId,
  }) async {
    final effectiveUnitId = _resolveUnitId(unitId);
    final effectiveSiteId = _resolveSiteId(siteId);
    final refetchSiteId = _knownSiteId(siteId);
    if (!isTestModeProvider()) {
      try {
        final deleted = await _repository.deleteHouseholdMember(
          unitId: effectiveUnitId,
          siteId: effectiveSiteId,
          residentId: residentId,
        );
        if (!deleted) return false;
        await fetchHouseholdMembers(effectiveUnitId);
        await fetchHomeOwners(siteId: refetchSiteId);
        publishChanges();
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
    publishChanges();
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
}
