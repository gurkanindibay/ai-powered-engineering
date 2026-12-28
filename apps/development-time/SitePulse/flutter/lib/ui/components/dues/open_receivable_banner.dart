import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../l10n/app_strings.dart';
import '../../../l10n/dues_strings.dart';
import '../../../testing/test_id.dart';

/// Shows the site's all-periods open receivable and debtor count whenever
/// [summary] carries debt outside the selected month.
class OpenReceivableBanner extends StatelessWidget {
  final ComplexCollectionSummary summary;
  final String testIdPrefix;
  final String unitsSuffix;

  const OpenReceivableBanner({
    super.key,
    required this.summary,
    required this.testIdPrefix,
    this.unitsSuffix = '',
  });

  @override
  Widget build(BuildContext context) {
    if (!summary.hasOlderDebt && !summary.hasOtherDebt) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + 2,
        ),
        decoration: BoxDecoration(
          color: SpTone.danger.tint(context),
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(
            color: SpTone.danger.accent(context).withValues(alpha: 0.3),
          ),
        ),
        child: Wrap(
          spacing: AppSpacing.lg,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            testId(
              '${testIdPrefix}_total_open_receivable',
              SpMetricValue(
                label: AppStrings.openReceivableAllPeriodsLabel,
                value: formatTry(summary.totalOpenReceivable),
                tone: SpTone.danger,
              ),
            ),
            testId(
              '${testIdPrefix}_total_debt_units',
              SpMetricValue(
                label: AppStrings.debtorUnitsLabel,
                value: '${summary.totalDebtUnitsCount}$unitsSuffix',
                tone: SpTone.danger,
              ),
            ),
            for (final note in [
              if (summary.hasOlderDebt)
                AppStrings.openReceivableIncludesOlderDebt(
                  formatTry(summary.olderDebtTotal),
                ),
              if (summary.hasOtherDebt)
                DuesStrings.openReceivableIncludesOtherDebt(
                  formatTry(summary.otherDebtTotal),
                ),
            ])
              Text(
                note,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 12,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
