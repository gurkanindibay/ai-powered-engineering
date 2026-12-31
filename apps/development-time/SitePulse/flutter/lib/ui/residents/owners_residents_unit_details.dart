part of 'owners_residents_module_page.dart';

/// Who is in the unit, and its read-only information view.
extension _UnitDetails on _UnitWorkspacePageState {
  Future<void> _changeHouseType(HomeOwnerItem ho) async {
    final type = await showSpSelection(
      context: context,
      title: 'Daire tipi seçin',
      options: widget.controller.houseTypes,
      labelOf: (t) => '${t.typeName} · ${formatTry(t.duesAmount)}',
      selected: widget.controller.houseTypes
          .where((t) => t.typeName == ho.houseType)
          .firstOrNull,
      idOf: (t) => 'house_type_option_${t.typeName}',
    );
    if (type == null || !mounted) return;
    final saved = await widget.controller.updateHomeOwner(
      unitId: ho.unitId,
      houseType: type.typeName,
    );
    if (!mounted) return;
    if (!saved) {
      SpToast.error(context, 'Daire tipi kaydedilemedi. Tekrar deneyin.');
      return;
    }
    await widget.controller.fetchHomeOwners();
    if (mounted) SpToast.success(context, 'Daire tipi güncellendi.');
  }

  Widget _identity(BuildContext context, HomeOwnerItem ho) {
    final occupant = ho.isTenantOccupied
        ? (ho.tenantFullName ?? '')
        : (ho.isOwnerOccupied ? ho.ownerFullName : '');
    Widget line(
      String label,
      String value, {
      String slot = '',
      int? personId,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: _personLink(
              context,
              value.isEmpty ? '—' : value,
              value.isEmpty ? null : personId,
              TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
              slot,
            ),
          ),
        ],
      ),
    );
    return testId(
      'workspace_identity',
      Container(
        key: const Key('workspace_identity'),
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            line(
              'Sakin',
              occupant,
              slot: 'occupant',
              personId: ho.isTenantOccupied
                  ? ho.tenantPersonId
                  : ho.ownerPersonId,
            ),
            line(
              'Kat Maliki',
              ho.ownerFullName,
              slot: 'owner',
              personId: ho.ownerPersonId,
            ),
            line('Muhatap', ho.activeResponsibleResidentName),
            const SizedBox(height: 8),
            _dualTabSwitcher(context, ho),
          ],
        ),
      ),
    );
  }

  /// A person's name; a link to the person card when the server gave a card id.
  Widget _personLink(
    BuildContext context,
    String name,
    int? personId,
    TextStyle style,
    String slot,
  ) {
    if (personId == null) return Text(name, style: style);
    return testId(
      'workspace_person_${slot}_$personId',
      InkWell(
        key: Key('workspace_person_${slot}_$personId'),
        onTap: () => widget.onOpenPerson(personId),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kMinTouchTarget),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              name,
              style: style.copyWith(
                decoration: TextDecoration.underline,
                color: AppColors.accentCyan,
              ),
            ),
          ),
        ),
      ),
      label: '$name kişi kartını aç',
    );
  }

  Widget _dualTabSwitcher(BuildContext context, HomeOwnerItem ho) {
    final editResidentsAction = widget
        .actionsFor(ho)
        .where((a) => a.id == 'edit_residents');
    final editOwnerAction = widget
        .actionsFor(ho)
        .where((a) => a.id == 'edit_owner');

    return Container(
      decoration: BoxDecoration(
        color: AppColors.background(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.border(context).withValues(alpha: 0.6),
        ),
      ),
      padding: const EdgeInsets.all(3),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: selectableSemantics(
                  selected: _cardTab == 0,
                  child: testId(
                    'module_tab_residents_${ho.unitId}',
                    InkWell(
                      key: Key('module_tab_residents_${ho.unitId}'),
                      onTap: () => _update(() => _cardTab = 0),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 6,
                          horizontal: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _cardTab == 0
                              ? AppColors.card(context)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: _cardTab == 0
                              ? Border.all(
                                  color: AppColors.accentGreen.withValues(
                                    alpha: 0.5,
                                  ),
                                )
                              : null,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.people_alt_outlined,
                              size: 14,
                              color: _cardTab == 0
                                  ? AppColors.accentGreen
                                  : AppColors.textSecondary(context),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                ho.isTenantOccupied
                                    ? 'Sakinler (${ho.tenantFullName ?? 'Kiracı'})'
                                    : (ho.isVacant
                                          ? 'Sakinler (Boş)'
                                          : 'Sakinler (${ho.ownerFullName})'),
                                style: TextStyle(
                                  color: _cardTab == 0
                                      ? AppColors.successText(context)
                                      : AppColors.textSecondary(context),
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: selectableSemantics(
                  selected: _cardTab == 1,
                  child: testId(
                    'module_tab_owner_${ho.unitId}',
                    InkWell(
                      key: Key('module_tab_owner_${ho.unitId}'),
                      onTap: () => _update(() => _cardTab = 1),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 6,
                          horizontal: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _cardTab == 1
                              ? AppColors.card(context)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: _cardTab == 1
                              ? Border.all(
                                  color: AppColors.accentCyan.withValues(
                                    alpha: 0.5,
                                  ),
                                )
                              : null,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              SpIcons.accessKey,
                              size: 14,
                              color: _cardTab == 1
                                  ? AppColors.accentCyan
                                  : AppColors.textSecondary(context),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Kat Maliki (${ho.ownerFullName.isNotEmpty ? ho.ownerFullName : 'Ev Sahibi'})',
                                style: TextStyle(
                                  color: _cardTab == 1
                                      ? AppColors.primaryText(context)
                                      : AppColors.textSecondary(context),
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_cardTab == 0) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ho.isTenantOccupied
                            ? 'Birincil Kiracı'
                            : (ho.isVacant ? 'Boş Daire' : 'Malik Mukim'),
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        ho.isTenantOccupied
                            ? (ho.tenantFullName ?? 'Kiracı')
                            : ho.ownerFullName,
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (editResidentsAction.isNotEmpty)
                  testId(
                    'module_edit_residents_${ho.unitId}',
                    OutlinedButton.icon(
                      key: Key('module_edit_residents_${ho.unitId}'),
                      onPressed: editResidentsAction.first.onTap,
                      icon: const Icon(SpIcons.edit, size: 11),
                      label: const Text(
                        'Düzenle',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.accentGreen,
                        side: const BorderSide(color: AppColors.accentGreen),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        minimumSize: const Size(0, kMinTouchTarget),
                      ),
                    ),
                  ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Kat Maliki (Mülk Sahibi)',
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        ho.ownerFullName.isNotEmpty
                            ? ho.ownerFullName
                            : 'Bilinmeyen Malik',
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (editOwnerAction.isNotEmpty)
                  testId(
                    'module_edit_owner_${ho.unitId}',
                    OutlinedButton.icon(
                      key: Key('module_edit_owner_${ho.unitId}'),
                      onPressed: editOwnerAction.first.onTap,
                      icon: const Icon(SpIcons.edit, size: 11),
                      label: const Text(
                        'Düzenle',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.accentCyan,
                        side: const BorderSide(color: AppColors.accentCyan),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        minimumSize: const Size(0, kMinTouchTarget),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _information(BuildContext context, HomeOwnerItem ho) {
    Widget section(String title, List<Widget> children) => Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
    Widget row(String label, String value, {String slot = '', int? personId}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
              ),
              _personLink(
                context,
                value,
                personId,
                TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
                slot,
              ),
            ],
          ),
        );
    Widget empty(String text) => Text(
      text,
      style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
    );
    final tenant = ho.tenantFullName ?? '';
    return testId(
      'workspace_information',
      Column(
        key: const Key('workspace_information'),
        children: [
          section('Genel Bakış', [
            row('Aylık Aidat', formatTry(ho.monthlyDues)),
            if (ho.houseType != null && ho.houseType!.isNotEmpty)
              row('Daire Tipi', ho.houseType!),
            if (widget.controller.userSession.hasPermission('PERSON_MANAGE') &&
                widget.controller.houseTypes.isNotEmpty)
              testId(
                'btn_change_house_type',
                TextButton.icon(
                  key: const Key('btn_change_house_type'),
                  onPressed: () => _changeHouseType(ho),
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(
                    ho.houseType == null || ho.houseType!.isEmpty
                        ? 'Daire tipi ata'
                        : 'Daire tipini değiştir',
                  ),
                ),
              ),
          ]),
          // Operating and capital ledgers stay separate.
          section('Cari Hesaplar', [
            row('İşletme Aidat Bakiyesi', formatTry(ho.operationalDuesBalance)),
            row('Demirbaş Bakiyesi', formatTry(ho.capitalDuesBalance)),
            row('Avans Bakiyesi', formatTry(ho.advanceBalance)),
          ]),
          section('Sakinler', [
            if (tenant.isNotEmpty)
              row(
                'Kiracı',
                tenant,
                slot: 'info_tenant',
                personId: ho.tenantPersonId,
              ),
            if (ho.isOwnerOccupied)
              row(
                'Kat Maliki İkameti',
                ho.ownerFullName,
                slot: 'info_owner_occupant',
                personId: ho.ownerPersonId,
              ),
            for (final m in ho.householdResidents)
              row(
                'Hane Üyesi',
                m.fullName,
                slot: 'info_member',
                personId: m.personId,
              ),
            if (tenant.isEmpty &&
                !ho.isOwnerOccupied &&
                ho.householdResidents.isEmpty)
              empty('Kayıtlı sakin yok.'),
          ]),
          section('Kat Malikleri', [
            if (ho.ownerFullName.trim().isNotEmpty)
              row(
                'Kat Maliki',
                ho.ownerFullName,
                slot: 'info_owner',
                personId: ho.ownerPersonId,
              )
            else
              empty('Kayıtlı kat maliki yok.'),
          ]),
        ],
      ),
    );
  }
}
