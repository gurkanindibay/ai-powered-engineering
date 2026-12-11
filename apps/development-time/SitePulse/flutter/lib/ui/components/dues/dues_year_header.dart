import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';

import '../../../testing/test_id.dart';
import '../year_close/year_close_labels.dart';

/// The months of one fiscal year in the period list, newest first.
class DuesPeriodYear {
  const DuesPeriodYear(this.year, this.periods);

  /// Null for the months no overview covers, e.g. when it could not be read.
  final FiscalYearOverview? year;
  final List<DuesPeriodItem> periods;
}

/// Groups [periods], already newest first, under [years] (UX-3, FY-6).
List<DuesPeriodYear> groupPeriodsByYear(
  List<DuesPeriodItem> periods,
  List<FiscalYearOverview> years,
) {
  final grouped = <DuesPeriodYear>[];
  final placed = <String>{};
  for (final year in years) {
    final ids = {for (final month in year.months) ?month.periodId};
    final members = [
      for (final period in periods)
        if (ids.contains(period.id)) period,
    ];
    placed.addAll(members.map((period) => period.id));
    grouped.add(DuesPeriodYear(year, members));
  }
  final rest = [
    for (final period in periods)
      if (!placed.contains(period.id)) period,
  ];
  if (rest.isNotEmpty) grouped.add(DuesPeriodYear(null, rest));
  return grouped;
}

/// A year's state, next step, owner and 12-month strip.
class DuesYearHeader extends StatelessWidget {
  const DuesYearHeader({
    super.key,
    required this.year,
    required this.accountantCloses,
  });

  final FiscalYearOverview year;
  final bool accountantCloses;

  static const _monthNames = [
    'Oca',
    'Şub',
    'Mar',
    'Nis',
    'May',
    'Haz',
    'Tem',
    'Ağu',
    'Eyl',
    'Eki',
    'Kas',
    'Ara',
  ];

  static String _monthName(String periodKey) {
    final parts = periodKey.split('-');
    final month = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (month == null || month < 1 || month > 12) return periodKey;
    return '${_monthNames[month - 1]} ${parts[0]}';
  }

  static String _monthLabel(FiscalYearMonth month) {
    final state = month.status == null
        ? null
        : DuesPeriodLifecycle.stateLabel(
            DuesPeriodStatus.fromCode(month.status!),
          );
    return [
      _monthName(month.periodKey),
      state ?? '—',
      if (month.reviewStatus == 'REVIEWED') 'incelendi',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final next = fiscalYearNextStep(
      year.state,
      accountantCloses: accountantCloses,
    );
    return testId(
      'fiscal_year_header_${year.year}',
      Column(
        key: Key('fiscal_year_header_${year.year}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('${year.year} mali yılı', style: textTheme.titleMedium),
              SpStatusBadge(
                label: fiscalYearStateLabel(year.state),
                tone: switch (year.state) {
                  'CLOSING' => SpTone.warning,
                  'CLOSED' || 'AUDITED' || 'LOCKED' => SpTone.success,
                  _ => SpTone.info,
                },
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          testId(
            'fiscal_year_next_step_${year.year}',
            Text(
              next.owner == null
                  ? next.action
                  : 'Sıradaki: ${next.action} · ${next.owner}',
              key: Key('fiscal_year_next_step_${year.year}'),
              style: textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          testId(
            'fiscal_year_strip_${year.year}',
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final month in year.months.reversed)
                  testId(
                    'fiscal_year_month_${month.periodKey}',
                    SpStatusBadge(
                      key: Key('fiscal_year_month_${month.periodKey}'),
                      label: _monthLabel(month),
                      tone: month.isClosed ? SpTone.success : SpTone.neutral,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
