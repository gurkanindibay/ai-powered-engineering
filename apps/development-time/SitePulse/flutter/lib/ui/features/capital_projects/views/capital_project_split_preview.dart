part of 'capital_project_wizard_page.dart';

extension _SplitPreview on _CapitalProjectWizardPageState {
  Widget _buildSplitPreviewCard(BuildContext context) {
    final budget = MoneyInput.parse(_budgetController.text).amount;
    if (budget == null || budget <= Decimal.zero) {
      return const SizedBox.shrink();
    }
    final schedule = _schedule(budget);
    final firstAmount = schedule.first.budget;
    final lastAmount = schedule.last.budget;
    final allEqual = schedule.every((item) => item.budget == firstAmount);
    final prefixEqual = schedule
        .take(schedule.length - 1)
        .every((item) => item.budget == firstAmount);
    final installmentText = allEqual
        ? 'Taksit tutarı: ${formatTry(firstAmount)}'
        : prefixEqual && schedule.length > 1
        ? PresubmitStrings.installmentPreviewWithLast(
            equalCount: schedule.length - 1,
            equalAmount: formatTry(firstAmount),
            lastAmount: formatTry(lastAmount),
          )
        : PresubmitStrings.installmentPreviewList(
            [
              for (final item in schedule)
                '${item.number}. ${formatTry(item.budget)}',
            ].join(', '),
          );
    final units = widget.unitCount;
    final hasUnits = units != null && units > 0;
    final perUnitTotal = hasUnits
        ? (budget / Decimal.fromInt(units)).toDecimal(
            scaleOnInfinitePrecision: 2,
          )
        : null;
    final perUnitInstallment = hasUnits
        ? (firstAmount / Decimal.fromInt(units)).toDecimal(
            scaleOnInfinitePrecision: 2,
          )
        : null;
    final lastDueDate = schedule.last.dueDate;

    return testId(
      'capital_project_split_preview',
      Container(
        key: const Key('capital_project_split_preview'),
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.accentCyan.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(
            color: AppColors.accentCyan.withValues(alpha: 0.25),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Önizleme (${schedule.length} Taksit)',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.primaryText(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$installmentText • Tarihler: ${trDay(_firstDueDate.toIso8601String())} – ${trDay(lastDueDate.toIso8601String())}',
              style: TextStyle(
                fontSize: Theme.of(context).textTheme.bodySmall?.fontSize ?? 12,
                color: AppColors.textPrimary(context),
              ),
            ),
            if (hasUnits &&
                perUnitTotal != null &&
                perUnitInstallment != null) ...[
              const SizedBox(height: 4),
              Text(
                _allocationBasis == 'BY_LAND_SHARE'
                    ? 'Daire başı ortalama ($units daire): ${formatTry(perUnitTotal)} toplam (${formatTry(perUnitInstallment)} / taksit) — kesin tutar arsa payına göre hesaplanır.'
                    : 'Daire başı eşit pay ($units daire): ${formatTry(perUnitTotal)} toplam (${formatTry(perUnitInstallment)} / taksit).',
                style: TextStyle(
                  fontSize:
                      Theme.of(context).textTheme.bodySmall?.fontSize ?? 12,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
