import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../sp_dialog_pages.dart';

/// Displays and updates automatic period-close and auditor review interval settings.
class BillingPeriodClosePolicySection extends StatelessWidget {
  const BillingPeriodClosePolicySection({
    super.key,
    required this.policy,
    required this.saving,
    required this.onSave,
  });

  final BillingPeriodClosePolicy policy;
  final bool saving;
  final Future<void> Function(BillingPeriodClosePolicy policy) onSave;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        testId(
          'billing_period_auto_close_toggle',
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Önceki ayı otomatik kapat'),
            subtitle: Text(
              policy.autoCloseEnabled
                  ? 'Ayın ${policy.autoCloseDay}. gününden itibaren, '
                        'hatırlatma gönderildikten 3 gün sonra ve kontroller '
                        'izin verirse önceki ay otomatik kapanır.'
                  : 'Kapalı: dönemleri siz kapatırsınız.',
            ),
            value: policy.autoCloseEnabled,
            onChanged: saving
                ? null
                : (value) => onSave(policy.copyWith(autoCloseEnabled: value)),
          ),
        ),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            testId(
              'billing_period_auto_close_day',
              TextButton(
                onPressed: saving || !policy.autoCloseEnabled
                    ? null
                    : () async {
                        final day = await showSpSelection<int>(
                          context: context,
                          title: 'Otomatik kapatma günü',
                          options: List.generate(25, (index) => index + 4),
                          labelOf: (value) => 'Ayın $value. günü',
                          selected: policy.autoCloseDay,
                          idOf: (value) => 'auto_close_day_$value',
                        );
                        if (day != null) {
                          await onSave(policy.copyWith(autoCloseDay: day));
                        }
                      },
                child: Text('Kapatma günü: ayın ${policy.autoCloseDay}.'),
              ),
            ),
            testId(
              'billing_period_max_open',
              TextButton(
                onPressed: saving
                    ? null
                    : () async {
                        final count = await showSpSelection<int>(
                          context: context,
                          title: 'Açık dönem uyarı sınırı',
                          options: List.generate(12, (index) => index + 1),
                          labelOf: (value) => '$value dönem',
                          selected: policy.maxOpenPeriods,
                          idOf: (value) => 'max_open_periods_$value',
                        );
                        if (count != null) {
                          await onSave(policy.copyWith(maxOpenPeriods: count));
                        }
                      },
                child: Text(
                  'Açık dönem uyarı sınırı: ${policy.maxOpenPeriods}',
                ),
              ),
            ),
            testId(
              'billing_period_review_interval',
              TextButton(
                onPressed: saving
                    ? null
                    : () async {
                        final months = await showSpSelection<int>(
                          context: context,
                          title: AppStrings.auditorReviewIntervalTitle,
                          options: const [1, 3, 6, 12],
                          labelOf: (value) => switch (value) {
                            1 =>
                              AppStrings
                                  .auditorReviewIntervalMonthlyRecommended,
                            3 =>
                              AppStrings.auditorReviewIntervalQuarterlyDefault,
                            6 => AppStrings.auditorReviewIntervalSemiAnnual,
                            12 => AppStrings.auditorReviewIntervalAnnual,
                            _ => '$value ayda bir',
                          },
                          selected: policy.auditorReviewIntervalMonths,
                          idOf: (value) => 'review_interval_$value',
                        );
                        if (months != null) {
                          await onSave(
                            policy.copyWith(
                              auditorReviewIntervalMonths: months,
                            ),
                          );
                        }
                      },
                child: Text(
                  'Denetim aralığı: '
                  '${policy.auditorReviewIntervalMonths == 1 ? AppStrings.auditorReviewIntervalMonthly : '${policy.auditorReviewIntervalMonths} ayda bir'}',
                ),
              ),
            ),
          ],
        ),
        Text(
          'Açık dönem sayısı bu sınırı aşarsa yöneticilere bildirim gider. '
          'Bu sınır otomatik kapanış ayarını değiştirmez.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
