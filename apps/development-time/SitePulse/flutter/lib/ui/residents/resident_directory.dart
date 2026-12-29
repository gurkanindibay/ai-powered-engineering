import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';
import '../../l10n/app_strings.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';

/// Search and filter choices of the unit directory. The shell owns them so they
/// survive switching tabs.
class ResidentDirectoryFilters {
  final TextEditingController searchController = TextEditingController();
  String query = '';
  String block = 'ALL';
  String occupancy = 'ALL';

  void dispose() => searchController.dispose();
}

/// Occupancy filter codes shared by the dashboard directory and the
/// standalone owners & residents module.
abstract final class OccupancyFilter {
  static const all = 'ALL';
  static const tenant = 'TENANT';
  static const owner = 'OWNER';
  static const vacant = 'VACANT';
}

/// Block value meaning "no block filter".
const allBlocksFilter = 'ALL';

/// Canonical block code: `"A Blok"`, `"a-blok"` and `"A"` all become `"A"`.
String normalizeBlockCode(String block) =>
    block.toUpperCase().replaceAll('BLOK', '').replaceAll(RegExp(r'[^A-Z0-9]'), '').trim();

/// Folds Turkish letters and repeated whitespace for directory search.
String foldDirectoryText(String value) => value
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('ç', 'c')
    .replaceAll('ğ', 'g')
    .replaceAll('ö', 'o')
    .replaceAll('ş', 's')
    .replaceAll('ü', 'u')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Distinct non-empty block names, case-insensitively de-duplicated, in
/// their original order.
List<String> distinctBlocks(Iterable<String> blocks) {
  final seen = <String>{};
  final result = <String>[];
  for (final b in blocks) {
    final t = b.trim();
    if (t.isNotEmpty && seen.add(t.toLowerCase())) result.add(t);
  }
  return result;
}

/// Sorts units by normalized block and integer unit number.
int compareUnitDirectoryItems(HomeOwnerItem first, HomeOwnerItem second, {bool descending = false}) {
  final blockOrder = normalizeBlockCode(first.block).compareTo(normalizeBlockCode(second.block));
  final unitOrder = first.unitNo.compareTo(second.unitNo);
  final order = blockOrder != 0 ? blockOrder : unitOrder != 0 ? unitOrder : first.floor.compareTo(second.floor);
  return descending ? -order : order;
}

/// Whether [ho] passes the block, occupancy and free-text filters.
///
/// Search covers owner, tenant, active responsible resident, household
/// members (name, phone, e-mail), unit number, phones, e-mails and block.
bool matchesResidentFilters(
  HomeOwnerItem ho, {
  String blockFilter = allBlocksFilter,
  String occupancyFilter = OccupancyFilter.all,
  String query = '',
}) {
  if (blockFilter != allBlocksFilter && normalizeBlockCode(ho.block) != normalizeBlockCode(blockFilter)) {
    return false;
  }
  switch (occupancyFilter) {
    case OccupancyFilter.tenant:
      if (!ho.isTenantOccupied) return false;
    case OccupancyFilter.owner:
      if (!ho.isOwnerOccupied) return false;
    case OccupancyFilter.vacant:
      if (!ho.isVacant) return false;
  }
  if (query.isEmpty) return true;

  final q = foldDirectoryText(query);
  final queryDigits = query.replaceAll(RegExp(r'[^0-9]'), '');
  bool has(String? value) {
    final text = value ?? '';
    return foldDirectoryText(text).contains(q) ||
        (queryDigits.length >= 3 && text.replaceAll(RegExp(r'[^0-9]'), '').contains(queryDigits));
  }
  return has(ho.ownerFullName) ||
      has(ho.tenantFullName) ||
      has(ho.activeResponsibleResidentName) ||
      ho.householdResidents.any((r) => has(r.fullName) || has(r.phone) || has(r.email)) ||
      ho.unitNo.toString().contains(q) ||
      has(ho.phone) ||
      has(ho.tenantPhone) ||
      has(ho.activeResponsiblePhone) ||
      has(ho.email) ||
      has(ho.tenantEmail) ||
      has(ho.block);
}

/// Occupancy counts for a list of units.
class ResidentOccupancyStats {
  final int totalUnits;
  final int tenantCount;
  final int ownerCount;
  final int vacantCount;
  final int totalCoResidents;

  const ResidentOccupancyStats({
    required this.totalUnits,
    required this.tenantCount,
    required this.ownerCount,
    required this.vacantCount,
    required this.totalCoResidents,
  });

  factory ResidentOccupancyStats.from(List<HomeOwnerItem> units) {
    return ResidentOccupancyStats(
      totalUnits: units.length,
      tenantCount: units.where((h) => h.isTenantOccupied).length,
      ownerCount: units.where((h) => h.isOwnerOccupied).length,
      vacantCount: units.where((h) => h.isVacant).length,
      totalCoResidents: units.fold<int>(0, (sum, h) => sum + h.householdResidents.length),
    );
  }

  /// Occupied share as a one-decimal percentage string (`"83.3"`), computed
  /// with integer counts only; `"0"` when there are no units.
  String get occupancyRate {
    if (totalUnits == 0) return '0';
    // Tenths of a percent, rounded half up, without floating point.
    final tenths = ((totalUnits - vacantCount) * 2000 + totalUnits) ~/ (2 * totalUnits);
    return '${tenths ~/ 10}.${tenths % 10}';
  }
}

/// "Sakin & Mülkiyet Durum Özeti" card: occupancy pill and five icon metrics.
///
/// [dense] is the compact variant embedded in the dashboard.
class ResidentSummary extends StatelessWidget {
  final ResidentOccupancyStats stats;
  final bool dense;

  const ResidentSummary({super.key, required this.stats, this.dense = false});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget metric(String label, int value, IconData icon, SpTone tone) => Expanded(
          child: SpIconMetric(label: label, value: '$value', icon: icon, tone: tone, dense: dense),
        );
    return Container(
      padding: dense
          ? const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm)
          : const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(dense ? AppRadius.control + 2 : AppRadius.card - 2),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final title = Row(
                children: [
                  ExcludeSemantics(
                    child: Icon(Icons.analytics_outlined,
                        size: dense ? 16 : 18,
                        color: SpTone.info.accent(context)),
                  ),
                  SizedBox(width: dense ? 6 : AppSpacing.sm),
                  Expanded(
                    child: Text(
                      AppStrings.residentSummaryTitle,
                      style: text.labelMedium?.copyWith(
                        color: AppColors.textPrimary(context),
                        fontSize: dense ? 12 : 13,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              );
              final occupancy = Container(
                padding: dense
                    ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
                    : const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 3),
                decoration: BoxDecoration(
                  color: SpTone.success.tint(context),
                  borderRadius: BorderRadius.circular(dense ? 6 : AppRadius.chip),
                ),
                child: Text(
                  'Doluluk: %${stats.occupancyRate.replaceAll('.', ',')}',
                  style: text.labelMedium?.copyWith(color: SpTone.success.foreground(context), fontWeight: FontWeight.bold),
                ),
              );
              final stacked = constraints.maxWidth < 520 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.3;
              return stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [title, const SizedBox(height: AppSpacing.xs), occupancy],
                    )
                  : Row(
                      children: [
                        Expanded(child: title),
                        const SizedBox(width: AppSpacing.sm),
                        occupancy,
                      ],
                    );
            },
          ),
          SizedBox(height: dense ? AppSpacing.sm : AppSpacing.md + 2),
          Row(
            children: [
              metric(AppStrings.totalUnits, stats.totalUnits, Icons.apartment, SpTone.info),
              metric(AppStrings.tenantOccupied, stats.tenantCount, SpIcons.accessKey, SpTone.success),
              metric(AppStrings.ownerOccupied, stats.ownerCount, SpIcons.home, SpTone.accent),
              metric(AppStrings.vacantUnit, stats.vacantCount, Icons.door_back_door, SpTone.warning),
              metric(AppStrings.householdResidents, stats.totalCoResidents, Icons.family_restroom, SpTone.info),
            ],
          ),
        ],
      ),
    );
  }
}
