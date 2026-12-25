import 'package:flutter/material.dart';

import '../../../testing/test_id.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../dashboard_controller.dart';
import '../dialogs/receipt_dialogs.dart';

/// The unit's recent ledger movements with shortcuts into the receipts.
class AccountActivitySection extends StatelessWidget {
  final DashboardController controller;

  const AccountActivitySection({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final transactions = controller.accountTransactions;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                'HESAP HAREKETLERİ →',
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            buttonSemantics(
              child: InkWell(
                onTap: () => showReceiptsDialog(context, controller),
                child: Text(
                  'Tümü',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border(context), width: 1),
          ),
          child: transactions.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 28,
                    horizontal: 16,
                  ),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(
                          Icons.history_toggle_off,
                          color: AppColors.textSecondary(context),
                          size: 36,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Henüz bir hesap hareketi bulunmuyor',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Yapılan aidat tahakkukları veya banka transferleri burada listelenir.',
                          style: TextStyle(
                            color: AppColors.textSecondary(context)
                                .withValues(alpha: 0.8),
                            fontSize: 12,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: transactions.asMap().entries.map((entry) {
                    final index = entry.key;
                    final item = entry.value;
                    final color = item.isAdvanceOffset
                        ? AppColors.accentCyan
                        : item.isCredit
                        ? AppColors.accentGreen
                        : AppColors.accentRed;
                    final icon = item.isAdvanceOffset
                        ? Icons.swap_horiz
                        : item.isCredit
                        ? (item.title.contains('FAST')
                              ? Icons.flash_on
                              : Icons.check_circle_outline)
                        : Icons.apartment;

                    return Column(
                      children: [
                        testId(
                          'ledger_row_$index',
                          InkWell(
                            onTap: item.isCredit
                                ? () => showSingleReceiptDetailDialog(
                                    context,
                                    controller,
                                    item,
                                  )
                                : null,
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                          color: color.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: Icon(
                                          icon,
                                          color: color,
                                          size: 20,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.title,
                                              style: TextStyle(
                                                color: AppColors.textPrimary(
                                                  context,
                                                ),
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              item.subtitle,
                                              style: TextStyle(
                                                color: AppColors.textSecondary(
                                                  context,
                                                ),
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    runSpacing: AppSpacing.xs,
                                    children: [
                                      Text(
                                        item.amountStr,
                                        style: TextStyle(
                                          color: color,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        item.date,
                                        style: TextStyle(
                                          color: AppColors.textSecondary(
                                            context,
                                          ),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (index < transactions.length - 1)
                          Divider(
                            height: 1,
                            thickness: 1,
                            indent: 14,
                            endIndent: 14,
                            color: AppColors.border(context),
                          ),
                      ],
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }
}
