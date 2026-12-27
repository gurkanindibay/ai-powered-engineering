import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../app_fullscreen_page.dart';
import '../sp_dialog_pages.dart';

/// Opens a full-screen confirmation page listing every flat, amount, total, and
/// delivery channel before dispatching a batch payment reminder.
Future<bool> showBatchReminderConfirmDialog(
  BuildContext context, {
  required List<DebtAgingBracketDto> brackets,
  String channel = AppStrings.reminderChannelEmail,
  bool Function(DebtAgingBracketDto bracket)? remindedToday,
}) async {
  final result = await showSpPage<bool>(
    context: context,
    builder: (_) => BatchReminderConfirmDialog(
      brackets: brackets,
      channel: channel,
      remindedToday: remindedToday,
    ),
  );
  return result ?? false;
}

class BatchReminderConfirmDialog extends StatelessWidget {
  final List<DebtAgingBracketDto> brackets;
  final String channel;

  /// Flats whose reminder already went out today; sending again is a no-op.
  final bool Function(DebtAgingBracketDto bracket)? remindedToday;

  const BatchReminderConfirmDialog({
    super.key,
    required this.brackets,
    this.channel = AppStrings.reminderChannelEmail,
    this.remindedToday,
  });

  @override
  Widget build(BuildContext context) {
    final total = brackets.fold<Decimal>(
      Decimal.zero,
      (sum, item) => sum + item.totalOutstanding,
    );

    return AppFullscreenPage(
      title: AppStrings.batchReminderTitle,
      subtitle: AppStrings.batchReminderSummary(
        brackets.length,
        formatTry(total),
      ),
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        maxWidth: 640,
        children: [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(AppStrings.cancelLabel),
          ),
          testId(
            'btn_confirm_remind_batch',
            FilledButton(
              key: const Key('btn_confirm_remind_batch'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text(AppStrings.batchReminderConfirmLabel),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              testId(
                'batch_reminder_channel',
                SpStatusBadge(
                  label: AppStrings.reminderChannelSummary(channel),
                  tone: SpTone.info,
                  icon: Icons.email_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            AppStrings.batchReminderListIntro,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.textSecondary(context)),
          ),
          const SizedBox(height: AppSpacing.sm),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: brackets.length,
            separatorBuilder: (_, _) =>
                Divider(height: 1, color: AppColors.border(context)),
            itemBuilder: (context, index) {
              final b = brackets[index];
              return testId(
                'batch_reminder_row_${b.unitId}',
                Padding(
                  key: Key('batch_reminder_row_${b.unitId}'),
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              b.unitLabel,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: AppColors.textPrimary(context),
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            Text(
                              b.residentName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: AppColors.textSecondary(context),
                                  ),
                            ),
                            if (remindedToday?.call(b) ?? false)
                              testId(
                                'batch_reminded_today_${b.unitId}',
                                const SpStatusBadge(
                                  label: 'Bugün hatırlatıldı',
                                  tone: SpTone.info,
                                  icon: Icons.mark_email_read_outlined,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        formatTry(b.totalOutstanding),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: SpTone.danger.foreground(context),
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
