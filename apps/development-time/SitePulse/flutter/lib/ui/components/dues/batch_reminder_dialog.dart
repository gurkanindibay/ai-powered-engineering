import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';

/// Shows a confirmation dialog listing every flat, amount, total, and delivery
/// channel before dispatching a batch payment reminder.
Future<bool> showBatchReminderConfirmDialog(
  BuildContext context, {
  required List<DebtAgingBracketDto> brackets,
  String channel = AppStrings.reminderChannelEmail,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => BatchReminderConfirmDialog(
      brackets: brackets,
      channel: channel,
    ),
  );
  return result ?? false;
}

class BatchReminderConfirmDialog extends StatelessWidget {
  final List<DebtAgingBracketDto> brackets;
  final String channel;

  const BatchReminderConfirmDialog({
    super.key,
    required this.brackets,
    this.channel = AppStrings.reminderChannelEmail,
  });

  @override
  Widget build(BuildContext context) {
    final total = brackets.fold<Decimal>(
      Decimal.zero,
      (sum, item) => sum + item.totalOutstanding,
    );

    return AlertDialog(
      title: const Text(AppStrings.batchReminderTitle),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
                Text(
                  '${brackets.length} daire • Toplam ${formatTry(total)}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Aşağıdaki dairelere ödeme hatırlatması gönderilecektir:',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary(context),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: brackets.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: AppColors.border(context)),
                itemBuilder: (context, index) {
                  final b = brackets[index];
                  return testId(
                    'batch_reminder_row_${b.unitId}',
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xs,
                      ),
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
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            formatTry(b.totalOutstanding),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: SpTone.danger.foreground(context),
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Vazgeç'),
        ),
        ElevatedButton(
          key: const Key('btn_confirm_remind_batch'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text(AppStrings.batchReminderConfirmLabel),
        ),
      ],
    );
  }
}
