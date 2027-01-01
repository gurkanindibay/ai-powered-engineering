import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse/ui/design_system/sp_filter_chip.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_page_header.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_skeleton.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/household_relationship.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/models/person_ref.dart';
import 'package:sitepulse_domain/domain/models/unit_state.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';

import '../../l10n/app_strings.dart';
import '../../l10n/occupancy_strings.dart';
import '../../l10n/presubmit_strings.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import '../payments/advance_exit_settlement_queue.dart';
import '../payments/finance_hub_page.dart';
import '../payments/finance_hub_section_link.dart';
import '../components/house_types_modal.dart';
import '../components/sp_dialog_pages.dart';
import '../components/sp_effective_date_field.dart';
import '../components/step_up_prompt.dart';
import '../dashboard/dashboard_controller.dart';
import '../dashboard/dialogs/community_dialogs.dart' show showInviteDialog;
import '../design_system/sp_clipboard.dart';
import '../design_system/sp_error_state.dart';
import '../payments/resident_statement_page.dart';
import 'advance_exit_settlement_fields.dart';
import 'block_units_create_page.dart';
import 'household_relationship_items.dart';
import 'land_share.dart';
import 'people_directory_page.dart';
import 'person_import_page.dart';
import '../components/dues/dues_flats_section.dart';
import '../components/dues/flat_reminders.dart';
import '../payments/unit_balances.dart';
import 'person_profile_page.dart';
import 'resident_directory.dart';
import 'responsible_contact_selection.dart';
import 'sale_clearance_panel.dart';
import 'sp_directory_scaffold.dart';
import 'sp_person_field.dart';
import 'tenant_exit_summary.dart';
import 'unit_directory_row.dart';
import '../components/tr_formats.dart';

part 'owners_residents_unit_card.dart';
part 'owners_residents_unit_workspace.dart';
part 'owners_residents_unit_details.dart';
part 'owners_residents_registration.dart';
part 'owners_residents_edit.dart';
part 'owners_residents_occupancy.dart';
part 'owners_residents_move_in_result.dart';
part 'owners_residents_settlement_guard.dart';
part 'owners_residents_server_date.dart';
part 'owners_residents_occupancy_details.dart';
part 'owners_residents_ownership.dart';
part 'owners_residents_units_tab.dart';
part 'owners_residents_bulk_house_type.dart';

/// Opens the resident workspace as a full-screen page, so a caller such as the
/// heating form can return to itself after assigning a flat (#2261 UX7-11).
Future<void> openResidentsModuleFullscreen(
  BuildContext context,
  DashboardController controller, {
  String? unitId,
}) async {
  await AppFullscreenPage.push<void>(
    context: context,
    builder: (_) => AppFullscreenPage(
      title: 'Sakinler & Malikler',
      maxWidth: 1100,
      child: OwnersResidentsModulePage(
        controller: controller,
        initialUnitId: unitId,
      ),
    ),
  );
  final siteId = controller.currentManagedSite?.id;
  await controller.fetchHomeOwners(siteId: siteId);
  await controller.fetchSiteManagerOverview(
    siteId: siteId,
    period: controller.selectedDuesMonth,
    includeAncillaryData: false,
  );
}

/// Unified embedded workspace for **Sakinler & Malikler** with two sub-tabs:
/// **Daireler** (unit directory + inline unit workspace) and **Kişiler**
/// (embedded people directory + person-first creation).
class OwnersResidentsModulePage extends StatefulWidget {
  final DashboardController controller;
  final ResidentDirectoryFilters? filters;
  final String? initialUnitId;
  final String? initialBlockFilter;
  final String? initialOccupancyFilter;

  /// Which workspace tab [initialUnitId] opens on.
  final UnitWorkspaceMode initialMode;

  /// Optional sub-tab index (0: Daireler, 1: Kişiler).
  final int? initialSubTab;
  final VoidCallback? onAddResident;
  final VoidCallback? onManageHouseTypes;
  final PersonRepository? _personRepository;
  final PersonDirectoryGateway? _personDirectoryGateway;
  final PaymentsPhase2Repository? _paymentsRepository;

  PersonRepository get personRepository =>
      _personRepository ?? RepositoryRegistry.person();

  PersonDirectoryGateway get personDirectoryGateway =>
      _personDirectoryGateway ?? RepositoryRegistry.personDirectory();

  PaymentsPhase2Repository get paymentsRepository =>
      _paymentsRepository ?? RepositoryRegistry.paymentsPhase2();

  const OwnersResidentsModulePage({
    super.key,
    required this.controller,
    this.filters,
    this.initialUnitId,
    this.initialBlockFilter,
    this.initialOccupancyFilter,
    this.initialMode = UnitWorkspaceMode.actions,
    this.initialSubTab,
    this.onAddResident,
    this.onManageHouseTypes,
    PersonRepository? personRepository,
    PersonDirectoryGateway? personDirectoryGateway,
    PaymentsPhase2Repository? paymentsRepository,
  }) : _personRepository = personRepository,
       _personDirectoryGateway = personDirectoryGateway,
       _paymentsRepository = paymentsRepository;

  @override
  State<OwnersResidentsModulePage> createState() =>
      _OwnersResidentsModulePageState();
}

class _OwnersResidentsModulePageState extends State<OwnersResidentsModulePage>
    with RestorationMixin, SingleTickerProviderStateMixin {
  final RestorableTextEditingController _searchController =
      RestorableTextEditingController();
  final RestorableString _blockFilterState = RestorableString(allBlocksFilter);
  final RestorableString _occupancyFilterState = RestorableString(
    OccupancyFilter.all,
  );
  final RestorableString _sortModeState = RestorableString('unit');
  final RestorableInt _activeSubTabState = RestorableInt(0);
  late final TabController _subTabController;
  final ValueNotifier<int> _peopleReloadTrigger = ValueNotifier<int>(0);
  StateSetter? _unitActionsSetState;
  String? _selectedUnitId;
  UnitWorkspaceMode _selectedUnitMode = UnitWorkspaceMode.actions;
  String? _highlightedUnitId;
  int? _highlightedPersonId;
  FocusNode? _pendingReturnFocusNode;
  final FocusNode _workspaceHeadingFocusNode = FocusNode(
    debugLabel: 'workspace_heading',
  );

  TextEditingController get _effectiveSearchController =>
      widget.filters?.searchController ?? _searchController.value;
  String get _searchQuery => _effectiveSearchController.text.trim();
  String get _blockFilter => widget.filters?.block ?? _blockFilterState.value;
  String get _occupancyFilter =>
      widget.filters?.occupancy ?? _occupancyFilterState.value;
  String get _sortMode => _sortModeState.value;
  final Map<String, int> _unitTabs = {}; // 0: Sakinler, 1: Kat Maliki
  final Map<String, FocusNode> _actionFocusNodes = {};
  final Map<String, FocusNode> _detailFocusNodes = {};

  FocusNode _getActionFocusNode(String id) => _actionFocusNodes.putIfAbsent(
    id,
    () => FocusNode(debugLabel: 'unit_action_$id'),
  );

  FocusNode _getDetailFocusNode(String id) => _detailFocusNodes.putIfAbsent(
    id,
    () => FocusNode(debugLabel: 'unit_detail_$id'),
  );

  @override
  void initState() {
    super.initState();
    _subTabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialSubTab ?? 0,
    );
    _subTabController.addListener(_onSubTabChanged);
    if (widget.initialUnitId != null && widget.initialUnitId!.isNotEmpty) {
      _selectedUnitId = widget.initialUnitId;
      _selectedUnitMode = widget.initialMode;
    }
  }

  @override
  void didUpdateWidget(covariant OwnersResidentsModulePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialUnitId != null &&
        widget.initialUnitId!.isNotEmpty &&
        widget.initialUnitId != oldWidget.initialUnitId) {
      _selectedUnitId = widget.initialUnitId;
      _selectedUnitMode = widget.initialMode;
      _switchSubTab(0);
    } else if (widget.initialSubTab != null &&
        widget.initialSubTab != oldWidget.initialSubTab) {
      _switchSubTab(widget.initialSubTab!);
    }
  }

  void _onSubTabChanged() {
    if (_subTabController.indexIsChanging) return;
    if (_activeSubTabState.value != _subTabController.index) {
      setState(() => _activeSubTabState.value = _subTabController.index);
    }
  }

  void _switchSubTab(int index) {
    if (index < 0 || index > 1) return;
    if (_subTabController.index != index) {
      _subTabController.animateTo(index);
    }
    if (_activeSubTabState.value != index) {
      setState(() => _activeSubTabState.value = index);
    }
  }

  void _selectUnit(
    HomeOwnerItem unit, {
    UnitWorkspaceMode mode = UnitWorkspaceMode.actions,
    FocusNode? returnFocusNode,
  }) {
    setState(() {
      _activeSubTabState.value = 0;
      if (_subTabController.index != 0) _subTabController.animateTo(0);
      _selectedUnitId = unit.unitId;
      _selectedUnitMode = mode;
      _pendingReturnFocusNode = returnFocusNode;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _workspaceHeadingFocusNode.requestFocus();
      final headingContext = _workspaceHeadingFocusNode.context;
      if (headingContext != null) {
        Scrollable.ensureVisible(
          headingContext,
          alignment: 0.0,
          duration: Duration.zero,
        );
      }
    });
  }

  void _closeSelectedUnit() {
    final returnNode = _pendingReturnFocusNode;
    setState(() {
      _selectedUnitId = null;
      _pendingReturnFocusNode = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) returnNode?.requestFocus();
    });
  }

  void _highlightAndScrollToUnit(String unitId) {
    setState(() {
      _highlightedUnitId = unitId;
      _selectedUnitId = null;
    });
  }

  @override
  String? get restorationId => 'owners_residents_directory';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_searchController, 'query');
    registerForRestoration(_blockFilterState, 'blockFilter');
    registerForRestoration(_occupancyFilterState, 'occupancyFilter');
    registerForRestoration(_sortModeState, 'sortMode');
    registerForRestoration(_activeSubTabState, 'activeSubTab');
    if (initialRestore) {
      _blockFilterState.value = widget.initialBlockFilter ?? allBlocksFilter;
      _occupancyFilterState.value =
          widget.initialOccupancyFilter ?? OccupancyFilter.all;
      if (widget.initialSubTab != null) {
        _activeSubTabState.value = widget.initialSubTab!;
      }
    }
    final restoredTab = _activeSubTabState.value.clamp(0, 1);
    if (_subTabController.index != restoredTab) {
      _subTabController.index = restoredTab;
    }
  }

  @override
  void dispose() {
    _subTabController.removeListener(_onSubTabChanged);
    _subTabController.dispose();
    _peopleReloadTrigger.dispose();
    _workspaceHeadingFocusNode.dispose();
    for (final fn in _actionFocusNodes.values) {
      fn.dispose();
    }
    _actionFocusNodes.clear();
    for (final fn in _detailFocusNodes.values) {
      fn.dispose();
    }
    _detailFocusNodes.clear();
    unregisterFromRestoration(_searchController);
    unregisterFromRestoration(_blockFilterState);
    unregisterFromRestoration(_occupancyFilterState);
    unregisterFromRestoration(_sortModeState);
    unregisterFromRestoration(_activeSubTabState);
    _searchController.dispose();
    _blockFilterState.dispose();
    _occupancyFilterState.dispose();
    _sortModeState.dispose();
    _activeSubTabState.dispose();
    super.dispose();
  }

  Future<void> _openCreatePerson() async {
    final created = await openCreatePersonFlow(
      context,
      personRepository: widget.personRepository,
      onAssignUnit: _assignUnitToPerson,
      onGiveRole: _giveRole,
    );
    if (created != null && mounted) {
      setState(() => _highlightedPersonId = created.personId);
      _peopleReloadTrigger.value++;
    }
  }

  Future<void> _assignUnitToPerson(PersonSummary person) async {
    final units = widget.controller.homeOwners;
    if (units.isEmpty) {
      await _openAddResident(context, initialOwner: person);
      return;
    }
    final picked = await showSpSelection<HomeOwnerItem>(
      context: context,
      title: '${person.fullName} için daire seçin',
      options: units,
      labelOf: (h) => h.unitNo > 0
          ? unitLabel(h.block, h.unitNo)
          : '${blockLabel(h.block)} · Daire Atanmadı',
      idOf: (h) => 'person_assign_unit_${h.unitId}',
    );
    if (picked == null || !mounted) return;
    _switchSubTab(0);
    await _openAddResident(context, initialUnit: picked, initialOwner: person);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final homeOwners = widget.controller.homeOwners;
        final isLoading = widget.controller.isLoadingHomeOwners;
        final availableBlocks = distinctBlocks(widget.controller.blocks);
        final activeTab = _activeSubTabState.value.clamp(0, 1);

        final filtered = homeOwners
            .where(
              (ho) => matchesResidentFilters(
                ho,
                blockFilter: _blockFilter,
                occupancyFilter: _occupancyFilter,
                query: _searchQuery,
              ),
            )
            .toList();
        filtered.sort(
          (a, b) => compareUnitDirectoryItems(
            a,
            b,
            descending: _sortMode == 'reverse',
          ),
        );

        final stats = ResidentOccupancyStats.from(homeOwners);
        final totalCount =
            widget.controller.collectionSummary.totalUnitsCount > 0
            ? widget.controller.collectionSummary.totalUnitsCount
            : homeOwners.length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SpPageHeader(
              title: 'Sakinler & Malikler',
              icon: Icons.people_alt_outlined,
              subtitle:
                  '${widget.controller.userSession.siteName} • Toplam $totalCount bağımsız bölüm (${homeOwners.length} kayıtlı)',
              actions: [
                if (activeTab == 0)
                  testId(
                    'add_resident_btn',
                    ElevatedButton.icon(
                      key: const Key('add_resident_btn'),
                      onPressed: () {
                        if (widget.onAddResident != null) {
                          widget.onAddResident!();
                        } else {
                          _openAddResident(context);
                        }
                      },
                      icon: const Icon(SpIcons.personAdd, size: 16),
                      label: const Text('Daireye Sakin Ata'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryFill,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.chip),
                        ),
                      ),
                    ),
                  )
                else
                  testId(
                    'add_person_btn',
                    ElevatedButton.icon(
                      key: const Key('add_person_btn'),
                      onPressed: _openCreatePerson,
                      icon: const Icon(SpIcons.personAdd, size: 16),
                      label: const Text('Yeni Kişi Ekle'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryFill,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.chip),
                        ),
                      ),
                    ),
                  ),
                if (activeTab == 0) ...[
                  testId(
                    'btn_units_import',
                    OutlinedButton.icon(
                      key: const Key('btn_units_import'),
                      onPressed: _openUnitsImport,
                      icon: const Icon(Icons.upload_file_outlined, size: 16),
                      label: const Text('İçe aktar'),
                    ),
                  ),
                  testId(
                    'btn_bulk_house_type',
                    OutlinedButton.icon(
                      key: const Key('btn_bulk_house_type'),
                      onPressed: _openBulkHouseType,
                      icon: const Icon(Icons.home_work_outlined, size: 16),
                      label: const Text('Toplu konut tipi'),
                    ),
                  ),
                ],
                testId(
                  'residents_more_menu',
                  PopupMenuButton<String>(
                    key: const Key('residents_more_menu'),
                    tooltip: 'Diğer işlemler',
                    icon: const Icon(Icons.more_vert),
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onSelected: (value) {
                      if (value == 'add_block') {
                        showBlockUnitsCreatePage(context, widget.controller);
                      } else if (value == 'house_types') {
                        if (widget.onManageHouseTypes != null) {
                          widget.onManageHouseTypes!();
                        } else {
                          showManageHouseTypesFullscreen(
                            context,
                            widget.controller,
                          );
                        }
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem<String>(
                        value: 'add_block',
                        child: testId(
                          'btn_add_block',
                          const Row(
                            key: Key('btn_add_block'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.apartment, size: 18),
                              SizedBox(width: AppSpacing.sm),
                              Text('Blok & Daire Ekle'),
                            ],
                          ),
                        ),
                      ),
                      PopupMenuItem<String>(
                        value: 'house_types',
                        child: testId(
                          'btn_house_types',
                          const Row(
                            key: Key('btn_house_types'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.home_work_outlined, size: 18),
                              SizedBox(width: AppSpacing.sm),
                              Text('Konut Tipleri & Tarifeler'),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Material(
              color: Colors.transparent,
              child: TabBar(
                controller: _subTabController,
                onTap: _switchSubTab,
                tabs: [
                  testId(
                    'module_units_directory_btn',
                    const Tab(
                      key: Key('module_units_directory_btn'),
                      text: 'Daireler',
                    ),
                  ),
                  testId(
                    'module_people_directory_btn',
                    const Tab(
                      key: Key('module_people_directory_btn'),
                      text: 'Kişiler',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (activeTab == 1)
              PeopleDirectoryPage(
                embedded: true,
                canManagePersons: widget.controller.userSession.hasPermission(
                  'PERSON_MANAGE',
                ),
                api: widget.personDirectoryGateway,
                personRepository: widget.personRepository,
                reloadTrigger: _peopleReloadTrigger,
                highlightedPersonId: _highlightedPersonId,
                onOpenUnit: _openUnitById,
                onGiveRole: _giveRole,
                onAssignUnit: _assignUnitToPerson,
                onChanged: _refreshPeople,
                flatsOf: _flatsOfPerson,
                loadBalances: _balanceLoader,
                onImported: () async {
                  final siteId = widget.controller.currentManagedSite?.id;
                  await Future.wait([
                    widget.controller.fetchBlocks(siteId: siteId),
                    widget.controller.fetchHomeOwners(siteId: siteId),
                    widget.controller.fetchDuesPeriods(),
                    widget.controller.fetchSiteManagerOverview(
                      siteId: siteId,
                      period: widget.controller.selectedDuesMonth,
                      includeAncillaryData: false,
                    ),
                  ]);
                },
                onPersonCreated: (p) =>
                    setState(() => _highlightedPersonId = p.personId),
              )
            else if (isLoading && homeOwners.isEmpty)
              testId('unit_directory_loading', const SpSkeletonList())
            else if (widget.controller.homeOwnersError != null &&
                homeOwners.isEmpty)
              testId(
                'unit_directory_error',
                SpErrorState(
                  error: widget.controller.homeOwnersError,
                  title: AppStrings.directoryLoadFailed,
                  message: AppStrings.directoryDetailsUnavailable,
                  onRetry: () => widget.controller.fetchHomeOwners(),
                ),
              )
            else ...[
              if (isLoading)
                testId(
                  'unit_directory_refreshing',
                  const LinearProgressIndicator(
                    key: Key('unit_directory_refreshing'),
                    minHeight: 2,
                  ),
                ),
              if (!isLoading &&
                  widget.controller.homeOwnersError != null &&
                  homeOwners.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: SpGuidanceCard(
                    icon: Icons.cloud_off_outlined,
                    title: AppStrings.directoryRefreshFailed,
                    message: AppStrings.directoryRefreshFallback,
                    tone: SpTone.warning,
                    tonedBorder: true,
                    action: testId(
                      'unit_directory_retry_btn',
                      TextButton.icon(
                        key: const Key('unit_directory_retry_btn'),
                        onPressed: () => widget.controller.fetchHomeOwners(
                          siteId: widget.controller.currentManagedSite?.id,
                        ),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text(AppStrings.retry),
                      ),
                    ),
                  ),
                ),
              if (landShareOutliers(homeOwners) case final outliers
                  when outliers.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: testId(
                    'land_share_outlier_warning',
                    SpGuidanceCard(
                      key: const Key('land_share_outlier_warning'),
                      icon: Icons.pie_chart_outline,
                      tone: SpTone.warning,
                      title: 'Arsa paylarını kontrol edin',
                      message:
                          '${outliers.length} dairenin arsa payı sitedeki olağan '
                          'paydan (${usualLandShare(homeOwners.map((h) => h.landShare))}) çok farklı: '
                          '${outliers.take(5).map((h) => '${unitLabel(h.block, h.unitNo)} (${landShareValue(h.landShare)})').join(', ')}'
                          '${outliers.length > 5 ? ' ve diğerleri' : ''}. '
                          'Paylaşımlar ve genel kurul nisabı bu paylara göre hesaplanır.',
                    ),
                  ),
                ),
              _buildUnitsSubTab(
                context,
                homeOwners: homeOwners,
                filtered: filtered,
                stats: stats,
                availableBlocks: availableBlocks,
              ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _openUnitActions(HomeOwnerItem unit) async {
    final focusNode = _getActionFocusNode(unit.unitId);
    await _openUnitWorkspace(
      unit,
      mode: UnitWorkspaceMode.actions,
      returnFocusNode: focusNode,
    );
  }

  Future<void> _openUnitDetails(HomeOwnerItem unit) async {
    final focusNode = _getDetailFocusNode(unit.unitId);
    await _openUnitWorkspace(
      unit,
      mode: UnitWorkspaceMode.information,
      returnFocusNode: focusNode,
    );
  }

  /// Rebuilds the list after a change made by one of the part files (they may not call
  /// the protected `setState` directly).
  void _update(VoidCallback change) {
    setState(change);
    _unitActionsSetState?.call(() {});
  }

  @visibleForTesting
  Widget buildUnitCard(HomeOwnerItem ho) => _buildUnitCard(ho);
}
