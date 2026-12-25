part of 'owners_residents_module_page.dart';

/// One row of the workspace action list.
class _WorkspaceAction {
  final String id;
  final String group;
  final String label;
  final String hint;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _WorkspaceAction({
    required this.id,
    required this.group,
    required this.label,
    required this.hint,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

/// The actions legal for [ho], in catalog order. Occupancy actions follow the unit's
/// allowed commands; the remaining rows depend on the people on record.
List<_WorkspaceAction> _workspaceActions(
  HomeOwnerItem ho, {
  required void Function(HomeOwnerItem ho) registerOwner,
  required void Function(HomeOwnerItem ho) selectContact,
  required void Function(HomeOwnerItem ho) addMember,
  required void Function(HomeOwnerItem ho) editResidents,
  required void Function(HomeOwnerItem ho) editOwner,
  required void Function(HomeOwnerItem ho, OccupancyCommand command) moveIn,
  required void Function(HomeOwnerItem ho, OccupancyCommand command)
  ownerMoveIn,
  required void Function(HomeOwnerItem ho) moveOut,
  required void Function(HomeOwnerItem ho) transfer,
  required void Function(HomeOwnerItem ho) history,
  required void Function(HomeOwnerItem ho) iban,
  required void Function(HomeOwnerItem ho) statement,
  required void Function(HomeOwnerItem ho) delete,
  VoidCallback? collect,
  VoidCallback? remind,
}) {
  const people = 'Kişiler';
  const residence = 'İkamet';
  const ownership = 'Mülkiyet';
  const unit = 'Daire';
  const other = 'Diğer';
  final hasOwner = ho.ownerFullName.trim().isNotEmpty;
  final hasOccupant = ho.isTenantOccupied || ho.isOwnerOccupied;

  _WorkspaceAction row(
    String id,
    String group,
    String label,
    String hint,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) => _WorkspaceAction(
    id: id,
    group: group,
    label: label,
    hint: hint,
    icon: icon,
    color: color,
    onTap: onTap,
  );

  return [
    if (collect != null)
      row(
        'collect',
        'Tahsilat',
        'Tahsilat Gir',
        'Bu dairenin açık borcuna ödeme kaydet',
        Icons.payments_outlined,
        AppColors.accentGreen,
        collect,
      ),
    if (remind != null)
      row(
        'remind',
        'Tahsilat',
        'Hatırlat',
        'Gecikmiş borç için e-posta hatırlatması gönder',
        Icons.send_outlined,
        AppColors.accentOrange,
        remind,
      ),
    if (!hasOwner && !hasOccupant)
      row(
        'register_owner',
        people,
        'Kat Maliki Tanımla',
        'Daire için kat maliki ve ikamet durumunu belirle',
        SpIcons.personAdd,
        AppColors.accentCyan,
        () => registerOwner(ho),
      ),
    if (hasOwner || hasOccupant)
      row(
        'select_contact',
        people,
        'Sorumluyu Seç',
        'Birincil muhatabı belirle',
        Icons.star_outline,
        AppColors.accentCyan,
        () => selectContact(ho),
      ),
    if (hasOccupant)
      row(
        'add_member',
        people,
        'Hane Üyesi Ekle',
        'Birlikte yaşayan kişiyi kaydet',
        Icons.family_restroom,
        AppColors.accentPurple,
        () => addMember(ho),
      ),
    if (hasOccupant)
      row(
        'edit_residents',
        people,
        'Sakinleri Düzenle',
        'Sakin bilgilerini güncelle',
        Icons.people_alt_outlined,
        AppColors.accentGreen,
        () => editResidents(ho),
      ),
    if (hasOwner)
      row(
        'edit_owner',
        people,
        'Kat Maliki Bilgileri',
        'Kat maliki bilgilerini güncelle',
        SpIcons.accessKey,
        AppColors.accentCyan,
        () => editOwner(ho),
      ),
    if (ho.allows(OccupancyCommand.tenantMoveIn))
      row(
        'tenant_move_in',
        residence,
        OccupancyCommand.tenantMoveIn.label,
        'Kiracıyı daireye yerleştir',
        SpIcons.accessKey,
        AppColors.accentGreen,
        () => moveIn(ho, OccupancyCommand.tenantMoveIn),
      ),
    if (ho.allows(OccupancyCommand.replaceTenant))
      row(
        'replace_tenant',
        residence,
        OccupancyCommand.replaceTenant.label,
        'Yeni kiracıyla devam et',
        Icons.swap_horiz,
        AppColors.accentGreen,
        () => moveIn(ho, OccupancyCommand.replaceTenant),
      ),
    if (ho.allows(OccupancyCommand.ownerRentsOut))
      row(
        'owner_rents_out',
        residence,
        OccupancyCommand.ownerRentsOut.label,
        'Daireyi bir kiracıya ver',
        SpIcons.accessKey,
        AppColors.accentGreen,
        () => moveIn(ho, OccupancyCommand.ownerRentsOut),
      ),
    if (ho.allows(OccupancyCommand.ownerMoveIn))
      row(
        'owner_move_in',
        residence,
        OccupancyCommand.ownerMoveIn.label,
        'Kat maliki daireye taşınsın',
        Icons.home_outlined,
        AppColors.accentCyan,
        () => ownerMoveIn(ho, OccupancyCommand.ownerMoveIn),
      ),
    if (ho.allows(OccupancyCommand.ownerTakesBack))
      row(
        'owner_takes_back',
        residence,
        OccupancyCommand.ownerTakesBack.label,
        'Kiracı çıkar, kat maliki taşınır',
        Icons.home_outlined,
        AppColors.accentCyan,
        () => ownerMoveIn(ho, OccupancyCommand.ownerTakesBack),
      ),
    if (ho.allows(OccupancyCommand.moveOut))
      row(
        'move_out',
        residence,
        OccupancyCommand.moveOut.label,
        'Mevcut sakini daireden çıkar',
        Icons.logout,
        AppColors.accentOrange,
        () => moveOut(ho),
      ),
    if (ho.allows(OccupancyCommand.titleTransfer))
      row(
        'transfer_ownership',
        ownership,
        OccupancyCommand.titleTransfer.label,
        'Mülkiyeti yeni kişiye devret',
        Icons.swap_calls,
        AppColors.accentPurple,
        () => transfer(ho),
      ),
    row(
      'history',
      unit,
      'Daire Tarihçesi',
      'Geçmiş ikamet ve mülkiyet kayıtları',
      Icons.history,
      AppColors.accentCyan,
      () => history(ho),
    ),
    row(
      'iban',
      unit,
      'Sanal IBAN',
      'Aidat ödemeleri için hesap bilgisi',
      Icons.account_balance,
      AppColors.accentPurple,
      () => iban(ho),
    ),
    row(
      'statement',
      unit,
      'Hesap Ekstresi',
      'Borç yaşlandırma, gecikme ve makbuzlar',
      Icons.receipt_long,
      AppColors.accentCyan,
      () => statement(ho),
    ),
    row(
      'delete',
      other,
      AppStrings.delete,
      'Daireyi sil',
      SpIcons.delete,
      AppColors.accentRed,
      () => delete(ho),
    ),
  ];
}

extension _UnitsTab on _OwnersResidentsModulePageState {
  Widget _buildUnitsSubTab(
    BuildContext context, {
    required List<HomeOwnerItem> homeOwners,
    required List<HomeOwnerItem> filtered,
    required ResidentOccupancyStats stats,
    required List<String> availableBlocks,
  }) {
    final wide = MediaQuery.sizeOf(context).width >= 1200;
    final hasSelected = _selectedUnitId != null && _selectedUnitId!.isNotEmpty;

    final emptyStateWidget = homeOwners.isEmpty
        ? (widget.controller.blocks.isEmpty
              ? testId(
                  'units_empty_state',
                  SpGuidanceCard(
                    key: const Key('units_empty_state'),
                    icon: Icons.apartment,
                    title: 'Henüz blok veya daire bulunmuyor',
                    message: 'Önce site bloklarını ve dairelerini oluşturun, ardından sakin atayın.',
                    prominent: true,
                    action: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      alignment: WrapAlignment.center,
                      children: [
                        testId(
                          'btn_add_block',
                          FilledButton.icon(
                            key: const Key('btn_add_block'),
                            onPressed: () => showBlockUnitsCreatePage(
                              context,
                              widget.controller,
                            ),
                            icon: const Icon(Icons.apartment, size: 16),
                            label: const Text('Blok & Daire Ekle'),
                          ),
                        ),
                        testId(
                          'empty_state_add_resident_btn',
                          OutlinedButton.icon(
                            key: const Key('empty_state_add_resident_btn'),
                            onPressed: () {
                              if (widget.onAddResident != null) {
                                widget.onAddResident!();
                              } else {
                                _openAddResident(context);
                              }
                            },
                            icon: const Icon(SpIcons.personAdd, size: 16),
                            label: const Text('Daireye Sakin Ata'),
                          ),
                        ),
                        testId(
                          'empty_state_retry_directory_btn',
                          TextButton.icon(
                            key: const Key('empty_state_retry_directory_btn'),
                            onPressed: () => widget.controller.fetchHomeOwners(
                              siteId: widget.controller.currentManagedSite?.id,
                            ),
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text(AppStrings.reloadDirectory),
                          ),
                        ),
                      ],
                    ),
                  ),
                  label: 'Henüz blok veya daire bulunmuyor',
                )
              : testId(
                  'units_empty_state',
                  SpGuidanceCard(
                    key: const Key('units_empty_state'),
                    icon: Icons.home_work_outlined,
                    title: 'Henüz daireye atanmış sakin bulunmuyor',
                    message: 'Site dizinini başlatmak için ilk daireye sakin veya malik atayın.',
                    prominent: true,
                    action: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      alignment: WrapAlignment.center,
                      children: [
                        testId(
                          'empty_state_add_resident_btn',
                          FilledButton.icon(
                            key: const Key('empty_state_add_resident_btn'),
                            onPressed: () {
                              if (widget.onAddResident != null) {
                                widget.onAddResident!();
                              } else {
                                _openAddResident(context);
                              }
                            },
                            icon: const Icon(SpIcons.personAdd, size: 16),
                            label: const Text('Daireye Sakin Ata'),
                          ),
                        ),
                        testId(
                          'empty_state_retry_directory_btn',
                          TextButton.icon(
                            key: const Key('empty_state_retry_directory_btn'),
                            onPressed: () => widget.controller.fetchHomeOwners(
                              siteId: widget.controller.currentManagedSite?.id,
                            ),
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text(AppStrings.reloadDirectory),
                          ),
                        ),
                      ],
                    ),
                  ),
                  label: 'Henüz daireye atanmış sakin bulunmuyor',
                ))
        : null;

    if (emptyStateWidget != null && !hasSelected) {
      return emptyStateWidget;
    }

    final directory = SpDirectoryScaffold<HomeOwnerItem>(
      restorationId: 'unit_directory_paging',
      resultKey: '$_searchQuery|$_blockFilter|$_occupancyFilter|$_sortMode',
      items: filtered,
      shrinkWrap: true,
      resultLabel: 'daire',
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ResidentSummary(stats: stats, dense: true),
          const SizedBox(height: AppSpacing.md),
          testId(
            'module_search_input',
            TextFormField(
              textInputAction: TextInputAction.search,
              key: const Key('module_search_input'),
              controller: _effectiveSearchController,
              onChanged: (val) {
                widget.filters?.query = val.trim();
                _update(() {});
              },
              decoration: InputDecoration(
                labelText: 'Daire, blok veya sakin ara',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                hintText: 'Daire, blok, sakin, malik veya telefon ara...',
                hintStyle: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 13,
                ),
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? testId(
                        'resident_search_clear_btn',
                        IconButton(
                          key: const Key('resident_search_clear_btn'),
                          tooltip: 'Aramayı temizle',
                          icon: const Icon(SpIcons.close, size: 18),
                          onPressed: () {
                            _effectiveSearchController.clear();
                            widget.filters?.query = '';
                            _update(() {});
                          },
                        ),
                      )
                    : null,
                filled: true,
                fillColor: AppColors.surface(context),
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 14,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  borderSide: BorderSide(color: AppColors.border(context)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  borderSide: BorderSide(color: AppColors.border(context)),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildOccupancyFilterChip(
                  'Tümü (${stats.totalUnits})',
                  OccupancyFilter.all,
                ),
                const SizedBox(width: AppSpacing.sm),
                _buildOccupancyFilterChip(
                  '${AppStrings.tenantOccupied} (${stats.tenantCount})',
                  OccupancyFilter.tenant,
                ),
                const SizedBox(width: AppSpacing.sm),
                _buildOccupancyFilterChip(
                  '${AppStrings.ownerOccupied} (${stats.ownerCount})',
                  OccupancyFilter.owner,
                ),
                const SizedBox(width: AppSpacing.sm),
                _buildOccupancyFilterChip(
                  '${AppStrings.vacantUnit} (${stats.vacantCount})',
                  OccupancyFilter.vacant,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildBlockFilterChip('Tüm Bloklar', allBlocksFilter),
                ...availableBlocks.map(
                  (block) => _buildBlockFilterChip(blockLabel(block), block),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Semantics(
              label: _sortMode == 'unit'
                  ? AppStrings.sortByUnitAscending
                  : AppStrings.sortByUnitDescending,
              child: testId(
                'module_unit_sort',
                DropdownButton<String>(
                  key: const Key('module_unit_sort'),
                  value: _sortMode,
                  isDense: true,
                  selectedItemBuilder: (context) {
                    return const ['unit', 'reverse'].map((mode) {
                      final label = mode == 'unit'
                          ? AppStrings.sortByUnitAscendingShort
                          : AppStrings.sortByUnitDescendingShort;
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Text(label),
                      );
                    }).toList();
                  },
                  items: const [
                    DropdownMenuItem(
                      value: 'unit',
                      child: Text(AppStrings.sortByUnitAscending),
                    ),
                    DropdownMenuItem(
                      value: 'reverse',
                      child: Text(AppStrings.sortByUnitDescending),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      _update(() => _sortModeState.value = value);
                    }
                  },
                ),
              ),
            ),
          ),
        ],
      ),
      emptyState: homeOwners.isEmpty
          ? (widget.controller.blocks.isEmpty
                ? testId(
                    'units_empty_state',
                    SpGuidanceCard(
                      key: const Key('units_empty_state'),
                      icon: Icons.apartment,
                      title: 'Henüz blok veya daire bulunmuyor',
                      message: 'Önce site bloklarını ve dairelerini oluşturun, ardından sakin atayın.',
                      prominent: true,
                      action: Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        alignment: WrapAlignment.center,
                        children: [
                          testId(
                            'btn_add_block',
                            FilledButton.icon(
                              key: const Key('btn_add_block'),
                              onPressed: () => showBlockUnitsCreatePage(
                                context,
                                widget.controller,
                              ),
                              icon: const Icon(Icons.apartment, size: 16),
                              label: const Text('Blok & Daire Ekle'),
                            ),
                          ),
                          testId(
                            'empty_state_add_resident_btn',
                            OutlinedButton.icon(
                              key: const Key('empty_state_add_resident_btn'),
                              onPressed: () {
                                if (widget.onAddResident != null) {
                                  widget.onAddResident!();
                                } else {
                                  _openAddResident(context);
                                }
                              },
                              icon: const Icon(SpIcons.personAdd, size: 16),
                              label: const Text('Daireye Sakin Ata'),
                            ),
                          ),
                          testId(
                            'empty_state_retry_directory_btn',
                            TextButton.icon(
                              key: const Key('empty_state_retry_directory_btn'),
                              onPressed: () =>
                                  widget.controller.fetchHomeOwners(
                                    siteId: widget
                                        .controller
                                        .currentManagedSite
                                        ?.id,
                                  ),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text(AppStrings.reloadDirectory),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : testId(
                    'units_empty_state',
                    SpGuidanceCard(
                      key: const Key('units_empty_state'),
                      icon: Icons.home_work_outlined,
                      title: 'Henüz daireye atanmış sakin bulunmuyor',
                      message: 'Site dizinini başlatmak için ilk daireye sakin veya malik atayın.',
                      prominent: true,
                      action: Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        alignment: WrapAlignment.center,
                        children: [
                          testId(
                            'empty_state_add_resident_btn',
                            FilledButton.icon(
                              key: const Key('empty_state_add_resident_btn'),
                              onPressed: () {
                                if (widget.onAddResident != null) {
                                  widget.onAddResident!();
                                } else {
                                  _openAddResident(context);
                                }
                              },
                              icon: const Icon(SpIcons.personAdd, size: 16),
                              label: const Text('Daireye Sakin Ata'),
                            ),
                          ),
                          testId(
                            'empty_state_retry_directory_btn',
                            TextButton.icon(
                              key: const Key('empty_state_retry_directory_btn'),
                              onPressed: () =>
                                  widget.controller.fetchHomeOwners(
                                    siteId: widget
                                        .controller
                                        .currentManagedSite
                                        ?.id,
                                  ),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text(AppStrings.reloadDirectory),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ))
          : testId(
              'units_filtered_empty_state',
              SpGuidanceCard(
                key: const Key('units_filtered_empty_state'),
                icon: Icons.person_search_outlined,
                title: 'Daire bulunamadı',
                message: 'Arama veya filtreleri temizleyerek tekrar deneyin.',
                action: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  alignment: WrapAlignment.center,
                  children: [
                    testId(
                      'module_unit_directory_reset',
                      TextButton(
                        key: const Key('module_unit_directory_reset'),
                        onPressed: () {
                          _effectiveSearchController.clear();
                          widget.filters?.query = '';
                          widget.filters?.block = allBlocksFilter;
                          widget.filters?.occupancy = OccupancyFilter.all;
                          _blockFilterState.value = allBlocksFilter;
                          _occupancyFilterState.value = OccupancyFilter.all;
                          _update(() {});
                        },
                        child: const Text('Filtreleri sıfırla'),
                      ),
                    ),
                    testId(
                      'search_in_people_btn',
                      TextButton.icon(
                        key: const Key('search_in_people_btn'),
                        onPressed: () => _switchSubTab(1),
                        icon: const Icon(Icons.badge_outlined, size: 16),
                        label: const Text('Kişiler içinde ara'),
                      ),
                    ),
                  ],
                ),
              ),
              label: 'Daire bulunamadı',
            ),
      itemBuilder: (context, unit, index) {
        final isHighlighted = _highlightedUnitId == unit.unitId;
        final row = UnitDirectoryRow(
          unit: unit,
          actionsFocusNode: _getActionFocusNode(unit.unitId),
          detailsFocusNode: _getDetailFocusNode(unit.unitId),
          onActions: () => _openUnitActions(unit),
          onDetails: () => _openUnitDetails(unit),
        );
        if (!isHighlighted) return row;
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: SpTone.success.accent(context), width: 2),
          ),
          child: row,
        );
      },
    );

    if (!hasSelected) return directory;

    final workspace = _UnitWorkspacePage(
      controller: widget.controller,
      unitId: _selectedUnitId!,
      initialMode: _selectedUnitMode,
      actionsFor: _workspaceActionsFor,
      onOpenPerson: _openPerson,
      embedded: true,
      onClose: _closeSelectedUnit,
      headingFocusNode: _workspaceHeadingFocusNode,
    );

    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 5, child: directory),
          const SizedBox(width: AppSpacing.lg),
          Expanded(flex: 4, child: workspace),
        ],
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeSelectedUnit();
      },
      child: workspace,
    );
  }

  Widget _buildOccupancyFilterChip(String label, String code) {
    return SpFilterChip(
      label: label,
      selected: _occupancyFilter == code,
      onSelected: () {
        final next = _occupancyFilter == code ? OccupancyFilter.all : code;
        widget.filters?.occupancy = next;
        _update(() => _occupancyFilterState.value = next);
      },
      id: 'module_occupancy_filter_$code',
    );
  }

  Widget _buildBlockFilterChip(String label, String code) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: SpFilterChip(
        label: label,
        selected: _blockFilter == code,
        onSelected: () {
          final next = _blockFilter == code ? allBlocksFilter : code;
          widget.filters?.block = next;
          _update(() => _blockFilterState.value = next);
        },
        tone: SpTone.accent,
        id: 'module_block_filter_$code',
      ),
    );
  }
}
