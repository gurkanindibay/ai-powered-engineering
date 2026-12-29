import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'reconciliation_debt_view.dart';

/// Header banner for single and batch reconciliation confirmation pages.
class ReconciliationConfirmationHeader extends StatelessWidget {
  const ReconciliationConfirmationHeader({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.accentGreen.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          child: Icon(icon, color: AppColors.accentGreen, size: 24),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: Theme.of(context).textTheme.bodyLarge!.fontSize,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Summary card for a single reconciliation queue item in the confirmation page.
class ReconciliationSingleItemCard extends StatelessWidget {
  const ReconciliationSingleItemCard({
    super.key,
    required this.item,
    required this.displayName,
    required this.occupant,
    required this.quote,
    required this.payerRoles,
    required this.movedTo,
    required this.onMove,
  });

  final ReconciliationQueueItem item;
  final String displayName;
  final String? occupant;
  final Future<ReconciliationDebtQuote?> quote;
  final Future<Map<String, ReconciliationPayer>> payerRoles;
  final String? movedTo;
  final ValueChanged<String?> onMove;

  @override
  Widget build(BuildContext context) {
    final txn = item.transaction;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: [
                    const Icon(
                      Icons.apartment,
                      color: AppColors.accentCyan,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      item.matchedUnitDesc,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      ' • $displayName',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: Theme.of(
                          context,
                        ).textTheme.bodySmall!.fontSize,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: Text(
                  formatTry(txn.amount),
                  style: TextStyle(
                    color: AppColors.successText(context),
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          if (occupant != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Daire sakini: $occupant',
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                ),
              ),
            ),
          if (item.matchedUnitId case final unitId?)
            MatchedDebtPanel(
              quote: quote,
              unitId: unitId,
              paying: txn.amount,
              matchId: item.matchId,
              payerRoles: payerRoles,
              movedTo: movedTo,
              onMove: onMove,
              actionIdPrefix: 'confirm_apply_other_',
              estimate: (owed) => Text(
                'Tahmini: ${describeReconciliationAllocation(item, owed: owed)}',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            txn.description,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
            ),
          ),
        ],
      ),
    );
  }
}

/// Summary list for batch reconciliation queue items in the confirmation page.
class ReconciliationBatchItemsSummary extends StatelessWidget {
  const ReconciliationBatchItemsSummary({
    super.key,
    required this.items,
    required this.quoteFor,
    required this.payerRoles,
    required this.movedTo,
    required this.onMove,
  });

  final List<ReconciliationQueueItem> items;
  final Future<ReconciliationDebtQuote?> Function(DateTime) quoteFor;
  final Future<Map<String, ReconciliationPayer>> payerRoles;
  final Map<String, String> movedTo;
  final void Function(String matchId, String? role) onMove;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: AppColors.border(context)),
      ),
      // Every match stays visible: the dialog body scrolls, not this list.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: List.generate(items.length, (i) {
          final item = items[i];
          final names = reconciliationPayerNames(item);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (i > 0) Divider(color: AppColors.border(context), height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 4,
                      children: [
                        const Icon(
                          Icons.apartment,
                          size: 14,
                          color: AppColors.accentCyan,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          item.matchedUnitDesc,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: Theme.of(
                              context,
                            ).textTheme.bodySmall!.fontSize,
                          ),
                        ),
                        if (names.payer != null)
                          Text(
                            ' • ${names.payer}',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: Theme.of(
                                context,
                              ).textTheme.bodySmall!.fontSize,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: Text(
                      formatTry(item.transaction.amount),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: Theme.of(
                          context,
                        ).textTheme.bodySmall!.fontSize,
                        color: AppColors.successText(context),
                      ),
                    ),
                  ),
                ],
              ),
              if (names.occupant != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Daire sakini: ${names.occupant}',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                    ),
                  ),
                ),
              if (item.matchedUnitId case final unitId?)
                MatchedDebtPanel(
                  quote: quoteFor(item.transaction.date),
                  earlier: earlierLines(items, item, movedTo),
                  unitId: unitId,
                  paying: item.transaction.amount,
                  matchId: item.matchId,
                  payerRoles: payerRoles,
                  movedTo: movedTo[item.matchId],
                  onMove: (role) => onMove(item.matchId, role),
                  actionIdPrefix: 'confirm_apply_other_',
                  estimate: (owed) => Text(
                    'Tahmini: ${describeReconciliationAllocation(item, owed: owed)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
            ],
          );
        }),
      ),
    );
  }
}
