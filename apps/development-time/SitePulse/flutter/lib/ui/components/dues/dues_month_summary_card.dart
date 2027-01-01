import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../l10n/app_strings.dart';
import '../tr_formats.dart';
import 'open_receivable_banner.dart';

/// Collection performance of the selected month on the dues screen.
class DuesMonthSummaryCard extends StatelessWidget {
  final ComplexCollectionSummary summary;
  final String selectedMonth;

  const DuesMonthSummaryCard({
    super.key,
    required this.summary,
    required this.selectedMonth,
    this.nothingBilled = false,
  });

  /// No month was ever billed, so "no debt" would not mean "up to date".
  final bool nothingBilled;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        gradient: isDark
            ? const LinearGradient(
                colors: [Color(0xFF1E293B), AppColors.darkBackground],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          width: 1.5,
        ),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runAlignment: WrapAlignment.spaceBetween,
            runSpacing: AppSpacing.xs,
            children: [
              Text(
                '$selectedMonth Tahsilat Performansı',
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.accentGreen.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  summary.totalExpected == Decimal.zero
                      ? (nothingBilled
                            ? 'Henüz tahakkuk yok'
                            : '₺0 Borç — Güncel')
                      : AppStrings.principalCollectedRate(
                          trRate(summary.collectionRate),
                        ),
                  style: TextStyle(
                    color: AppColors.successText(context),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              Text(
                formatTry(summary.totalCollected),
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                AppStrings.principalTotal(formatTry(summary.totalExpected)),
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: summary.totalExpected == Decimal.zero
                  ? 0.0
                  : summary.collectionPercentage / 100.0,
              backgroundColor: AppColors.card(context),
              valueColor: const AlwaysStoppedAnimation<Color>(
                AppColors.accentGreen,
              ),
              minHeight: 6,
            ),
          ),
          const SizedBox(height: 14),
          // Summary metrics wrap when the available width is compact.
          Wrap(
            spacing: AppSpacing.xl,
            runSpacing: AppSpacing.md,
            children: [
              SpMetricValue(
                label: AppStrings.totalUnits,
                value: '${summary.totalUnitsCount}',
              ),
              SpMetricValue(
                label: AppStrings.periodPaidUnits,
                value: '${summary.paidUnitsCount} Daire',
                tone: SpTone.success,
              ),
              SpMetricValue(
                label: AppStrings.periodUnpaidUnits,
                value: '${summary.unpaidUnitsCount} Daire',
                tone: SpTone.danger,
              ),
              SpMetricValue(
                label: selectedMonth.isEmpty
                    ? '${AppStrings.remainingDebt} (eski borçlar dahil)'
                    : '${AppStrings.remainingDebt} (${trMonthLabel(selectedMonth)})',
                value: formatTry(summary.totalOverdueAmount),
                tone: SpTone.warning,
              ),
            ],
          ),
          OpenReceivableBanner(
            summary: summary,
            testIdPrefix: 'dues',
            unitsSuffix: ' Daire',
          ),
        ],
      ),
    );
  }
}
