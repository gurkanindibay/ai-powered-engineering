import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../testing/test_id.dart';

/// One-line overview of the billing periods on the dues screen. The full
/// period list and its close / reopen actions live on their own page so they
/// do not push the dues segments off screen.
class DuesPeriodSummaryStrip extends StatelessWidget {
  const DuesPeriodSummaryStrip({
    super.key,
    required this.periods,
    required this.onManage,
  });

  final List<DuesPeriodItem> periods;

  /// Opens the full period management page.
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    int count(DuesPeriodStatus status) =>
        periods.where((p) => p.periodStatus == status).length;
    final open = count(DuesPeriodStatus.active);
    final closed = count(DuesPeriodStatus.closed);
    final draft = count(DuesPeriodStatus.draft);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                Text(
                  'Aidat dönemleri',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                testId(
                  'period_summary_open',
                  SpStatusBadge(
                    label: '$open açık',
                    tone: open > 1 ? SpTone.warning : SpTone.success,
                  ),
                ),
                testId(
                  'period_summary_closed',
                  SpStatusBadge(label: '$closed kapalı', tone: SpTone.neutral),
                ),
                if (draft > 0)
                  testId(
                    'period_summary_draft',
                    SpStatusBadge(label: '$draft taslak', tone: SpTone.warning),
                  ),
              ],
            ),
            testId(
              'btn_open_period_management',
              OutlinedButton.icon(
                key: const Key('btn_open_period_management'),
                onPressed: onManage,
                icon: const Icon(Icons.event_note_outlined, size: 18),
                label: const Text('Dönemleri yönet'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
