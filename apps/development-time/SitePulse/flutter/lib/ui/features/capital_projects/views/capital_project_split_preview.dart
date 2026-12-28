part of 'capital_project_wizard_page.dart';

extension _SplitPreview on _CapitalProjectWizardPageState {
  Widget _buildSplitPreviewCard(BuildContext context) {
    final budget = MoneyInput.parse(_budgetController.text).amount;
    if (budget == null || budget <= Decimal.zero) {
      return const SizedBox.shrink();
    }
    final perInstallment = (budget / Decimal.fromInt(_installmentsCount))
        .toDecimal(scaleOnInfinitePrecision: 2);
    final units = widget.unitCount;
    final hasUnits = units != null && units > 0;
    final perUnitTotal = hasUnits
        ? (budget / Decimal.fromInt(units)).toDecimal(
            scaleOnInfinitePrecision: 2,
          )
        : null;
    final perUnitInstallment = hasUnits
        ? (perInstallment / Decimal.fromInt(units)).toDecimal(
            scaleOnInfinitePrecision: 2,
          )
        : null;
    final lastDueDate = _dueDate(_installmentsCount);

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
              'Önizleme ($_installmentsCount Taksit)',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.primaryText(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Taksit tutarı: ${formatTry(perInstallment)} • Tarihler: ${trDay(_firstDueDate.toIso8601String())} – ${trDay(lastDueDate.toIso8601String())}',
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
