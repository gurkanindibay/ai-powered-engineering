import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../testing/test_id.dart';

/// Period controls shown beside the dues month selector: the selected
/// month's status, a warning when several months are still open, and the
/// entry to the full period management page.
class DuesPeriodQuickActions extends StatelessWidget {
  const DuesPeriodQuickActions({
    super.key,
    required this.periods,
    required this.selectedMonth,
    required this.onManage,
  });

  final List<DuesPeriodItem> periods;

  /// The month chosen in the selector; matched against period names.
  final String selectedMonth;

  /// Opens the full period management page.
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    DuesPeriodItem? selected;
    for (final period in periods) {
      if (period.periodName == selectedMonth) selected = period;
    }
    final openCount = periods
        .where((p) => p.periodStatus == DuesPeriodStatus.active)
        .length;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        if (selected case final period?)
          testId(
            'selected_period_status',
            SpStatusBadge(
              key: const Key('selected_period_status'),
              label: switch (period.periodStatus) {
                DuesPeriodStatus.draft => 'TASLAK',
                DuesPeriodStatus.active => 'AÇIK',
                DuesPeriodStatus.closed => 'KAPALI',
              },
              tone: switch (period.periodStatus) {
                DuesPeriodStatus.draft => SpTone.warning,
                DuesPeriodStatus.active => SpTone.success,
                DuesPeriodStatus.closed => SpTone.neutral,
              },
            ),
          ),
        if (openCount > 1)
          testId(
            'period_summary_open',
            SpStatusBadge(
              key: const Key('period_summary_open'),
              label: '$openCount açık dönem',
              tone: SpTone.warning,
            ),
          ),
        testId(
          'btn_open_period_management',
          OutlinedButton.icon(
            key: const Key('btn_open_period_management'),
            onPressed: onManage,
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 36),
            ),
            icon: const Icon(Icons.event_note_outlined, size: 16),
            label: const Text('Dönemleri yönet'),
          ),
        ),
      ],
    );
  }
}
