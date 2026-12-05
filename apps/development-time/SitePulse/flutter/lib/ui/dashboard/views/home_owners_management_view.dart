import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import '../../design_system/sp_error_state.dart';
import '../../design_system/sp_filter_chip.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_page_header.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_skeleton.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';

import '../../residents/block_units_create_page.dart';
import '../../residents/owners_residents_module_page.dart';
import '../../residents/resident_directory.dart';
import '../../residents/unit_directory_row.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../dashboard_controller.dart';

/// Search and filter choices of the unit directory. The shell owns them so they
/// survive switching tabs.
class ResidentDirectoryFilters {
  final TextEditingController searchController = TextEditingController();
  String query = '';
  String block = 'ALL';
  String occupancy = 'ALL';

  void dispose() => searchController.dispose();
}

/// The site manager's directory of owners and residents.
class HomeOwnersManagementView extends StatefulWidget {
  final DashboardController controller;
  final ResidentDirectoryFilters filters;
  final VoidCallback onAddResident;
  final VoidCallback onManageHouseTypes;

  const HomeOwnersManagementView({
    super.key,
    required this.controller,
    required this.filters,
    required this.onAddResident,
    required this.onManageHouseTypes,
  });

  @override
  State<HomeOwnersManagementView> createState() =>
      _HomeOwnersManagementViewState();
}

class _HomeOwnersManagementViewState extends State<HomeOwnersManagementView> {
  @override
  Widget build(BuildContext context) {
    final homeOwners = widget.controller.homeOwners;
    final isLoading = widget.controller.isLoadingHomeOwners;

    if (isLoading && homeOwners.isEmpty) {
      return testId('unit_directory_loading', const SpSkeletonList());
    }
    if (widget.controller.homeOwnersError != null && homeOwners.isEmpty) {
      return testId(
        'unit_directory_error',
        SpErrorState(
          error: widget.controller.homeOwnersError,
          title: AppStrings.directoryLoadFailed,
          message: AppStrings.directoryDetailsUnavailable,
          onRetry: () => widget.controller.fetchHomeOwners(),
        ),
      );
    }

    final availableBlocks = distinctBlocks(widget.controller.blocks);
    final stats = ResidentOccupancyStats.from(homeOwners);

    final filtered = homeOwners
        .where(
          (ho) => matchesResidentFilters(
            ho,
            blockFilter: widget.filters.block,
            occupancyFilter: widget.filters.occupancy,
            query: widget.filters.query,
          ),
        )
        .toList();

    final totalCount = widget.controller.collectionSummary.totalUnitsCount > 0
        ? widget.controller.collectionSummary.totalUnitsCount
        : homeOwners.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SpPageHeader(
          title: 'Kat Malikleri & Sakinler Yönetimi',
          icon: Icons.people_alt_outlined,
          subtitle:
              '${widget.controller.userSession.siteName} • Toplam $totalCount bağımsız bölüm (${homeOwners.length} kayıtlı)',
          actions: [
            testId(
              'add_resident_btn',
              ElevatedButton.icon(
                key: const Key('add_resident_btn'),
                onPressed: widget.onAddResident,
                icon: const Icon(SpIcons.personAdd, size: 15),
                label: const Text(
                  'Yeni Sakin Ekle',
                  style: TextStyle(fontSize: 12),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryFill,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 30),
                ),
              ),
            ),
            testId(
              'btn_add_block',
              OutlinedButton.icon(
                key: const Key('btn_add_block'),
                onPressed: _openAddBlock,
                icon: const Icon(Icons.apartment, size: 15),
                label: const Text('Blok & Daire Ekle'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.accentCyan,
                  side: const BorderSide(color: AppColors.accentCyan),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 30),
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: widget.onManageHouseTypes,
              icon: const Icon(Icons.home_work_outlined, size: 15),
              label: const Text(
                'Konut Tipleri & Tarifeler',
                style: TextStyle(fontSize: 12),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.accentPurple,
                side: const BorderSide(color: AppColors.accentPurple),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                minimumSize: const Size(0, 30),
              ),
            ),
            testId(
              'open_owners_residents_module',
              OutlinedButton.icon(
                key: const Key('open_owners_residents_module'),
                onPressed: () {
                  AppFullscreenPage.push<Object?>(
                    context: context,
                    builder: (_) => OwnersResidentsModulePage(
                      controller: widget.controller,
                    ),
                  );
                },
                icon: const Icon(Icons.fullscreen, size: 16),
                label: const Text(
                  'Tam Ekran Modu',
                  style: TextStyle(fontSize: 12),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.accentCyan,
                  side: const BorderSide(color: AppColors.accentCyan),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 30),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ],
        ),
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
          SpGuidanceCard(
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
        const SizedBox(height: AppSpacing.lg),

        // Live KPI Metrics Bar
        ResidentSummary(stats: stats, dense: true),

        const SizedBox(height: 8),

        // Search & Filter
        testId(
          'resident_search_field',
          TextFormField(
            textInputAction: TextInputAction.search,
            controller: widget.filters.searchController,
            key: const Key('resident_search_field'),
            onChanged: (val) {
              setState(() {
                widget.filters.query = val.trim();
              });
            },
            decoration: InputDecoration(
              labelText: 'Sakin ara',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              hintText: 'İsim, daire no, telefon veya e-posta ile ara...',
              hintStyle: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
              ),
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: widget.filters.query.isNotEmpty
                  ? testId(
                      'resident_search_clear_btn',
                      IconButton(
                        key: const Key('resident_search_clear_btn'),
                        tooltip: 'Aramayı temizle',
                        icon: const Icon(SpIcons.close, size: 16),
                        onPressed: () {
                          widget.filters.searchController.clear();
                          setState(() {
                            widget.filters.query = '';
                          });
                        },
                      ),
                    )
                  : null,
              filled: true,
              fillColor: AppColors.surface(context),
              contentPadding: const EdgeInsets.symmetric(
                vertical: 8,
                horizontal: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: AppColors.border(context)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: AppColors.border(context)),
              ),
            ),
          ),
        ),

        const SizedBox(height: 6),

        // Occupancy status and Block filter chips in one scrollable row
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildOccupancyFilterChip(
                'Tümü (${stats.totalUnits})',
                OccupancyFilter.all,
              ),
              const SizedBox(width: 6),
              _buildOccupancyFilterChip(
                '${AppStrings.tenantOccupied} (${stats.tenantCount})',
                OccupancyFilter.tenant,
              ),
              const SizedBox(width: 6),
              _buildOccupancyFilterChip(
                '${AppStrings.ownerOccupied} (${stats.ownerCount})',
                OccupancyFilter.owner,
              ),
              const SizedBox(width: 6),
              _buildOccupancyFilterChip(
                '${AppStrings.vacantUnit} (${stats.vacantCount})',
                OccupancyFilter.vacant,
              ),
              const SizedBox(width: 8),
              Container(width: 1, height: 16, color: AppColors.border(context)),
              const SizedBox(width: 8),
              _buildBlockFilterChip('Tümü', allBlocksFilter),
              ...availableBlocks.map((b) => _buildBlockFilterChip(b, b)),
            ],
          ),
        ),

        const SizedBox(height: 8),

        // List of residents
        if (filtered.isEmpty)
          homeOwners.isEmpty
              ? testId(
                  'units_empty_state',
                  SpGuidanceCard(
                    key: const Key('units_empty_state'),
                    icon: Icons.home_work_outlined,
                    title: 'Henüz daire veya sakin bulunmuyor',
                    message: 'Site dizinini başlatmak için ilk sakin veya daireyi ekleyin.',
                    prominent: true,
                    action: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        testId(
                          'empty_state_add_resident_btn',
                          ElevatedButton.icon(
                            key: const Key('empty_state_add_resident_btn'),
                            onPressed: widget.onAddResident,
                            icon: const Icon(SpIcons.personAdd, size: 16),
                            label: const Text('Yeni Sakin Ekle'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryFill,
                              foregroundColor: Colors.white,
                            ),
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
                  label: 'Henüz daire veya sakin bulunmuyor',
                )
              : testId(
                  'units_filtered_empty_state',
                  SpGuidanceCard(
                    key: const Key('units_filtered_empty_state'),
                    icon: Icons.person_search_outlined,
                    title: 'Aramaya uygun sakin bulunamadı',
                    message: 'Farklı bir arama terimi deneyebilir veya filtreyi temizleyebilirsiniz.',
                    action: testId(
                      'empty_state_reset_filters_btn',
                      TextButton(
                        key: const Key('empty_state_reset_filters_btn'),
                        onPressed: () {
                          widget.filters.searchController.clear();
                          setState(() {
                            widget.filters.query = '';
                            widget.filters.block = allBlocksFilter;
                            widget.filters.occupancy = OccupancyFilter.all;
                          });
                        },
                        child: const Text('Filtreleri sıfırla'),
                      ),
                    ),
                  ),
                  label: 'Aramaya uygun sakin bulunamadı',
                )
        else
          ...filtered.map(
            (ho) => UnitDirectoryRow(
              unit: ho,
              onActions: () => _openUnitInModule(ho, UnitWorkspaceMode.actions),
              onDetails: () =>
                  _openUnitInModule(ho, UnitWorkspaceMode.information),
            ),
          ),
      ],
    );
  }

  /// Unit actions run in the owners & residents module, whose pages choose or create a
  /// person card with `SpPersonField` (REQ-042); this tab only lists the units.
  void _openUnitInModule(HomeOwnerItem unit, UnitWorkspaceMode mode) {
    AppFullscreenPage.push<Object?>(
      context: context,
      builder: (_) => OwnersResidentsModulePage(
        controller: widget.controller,
        initialUnitId: unit.unitId,
        initialMode: mode,
      ),
    );
  }

  /// Opens the block & units form; the manager builds site structure before
  /// registering anyone in it (#285).
  void _openAddBlock() {
    unawaited(showBlockUnitsCreatePage(context, widget.controller));
  }

  Widget _buildOccupancyFilterChip(String label, String code) {
    return SpFilterChip(
      label: label,
      selected: widget.filters.occupancy == code,
      onSelected: () => setState(() => widget.filters.occupancy = code),
      id: 'directory_occupancy_filter_$code',
    );
  }

  Widget _buildBlockFilterChip(String label, String code) {
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: SpFilterChip(
        label: label,
        selected: widget.filters.block == code,
        onSelected: () => setState(() => widget.filters.block = code),
        id: 'directory_block_filter_$code',
      ),
    );
  }
}
