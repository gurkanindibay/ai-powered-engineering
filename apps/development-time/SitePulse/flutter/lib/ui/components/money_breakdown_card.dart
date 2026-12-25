import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

/// One flat or month of a money list (#1844): the name, the figure to compare
/// right-aligned, and the other figures as label and value rows, so nothing
/// wraps into a run-on sentence on a phone.
class MoneyBreakdownCard extends StatelessWidget {
  const MoneyBreakdownCard({
    super.key,
    required this.title,
    required this.values,
    this.amountLabel,
    this.amount,
    this.highlight = false,
  });

  final String title;
  final List<(String, String)> values;
  final String? amountLabel;
  final String? amount;

  /// Marks a row that needs attention, such as an unpaid flat.
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final primary = TextStyle(
      color: AppColors.textPrimary(context),
      fontSize: SpFontSize.body,
      fontWeight: FontWeight.w700,
      fontFeatures: SpTypography.tabularFigures,
    );
    final secondary = TextStyle(
      color: AppColors.textSecondary(context),
      fontSize: SpFontSize.caption,
      fontFeatures: SpTypography.tabularFigures,
    );
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(
          color: highlight ? AppColors.accentOrange : AppColors.border(context),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: primary)),
              if (amount != null)
                Text(
                  amountLabel == null ? amount! : '$amountLabel $amount',
                  style: highlight
                      ? primary.copyWith(color: AppColors.warningText(context))
                      : primary,
                ),
            ],
          ),
          for (final (label, value) in values)
            Row(
              children: [
                Expanded(child: Text(label, style: secondary)),
                Text(value, style: secondary),
              ],
            ),
        ],
      ),
    );
  }
}
