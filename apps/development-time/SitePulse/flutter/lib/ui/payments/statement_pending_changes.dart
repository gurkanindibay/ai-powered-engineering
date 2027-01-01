import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';

import '../../testing/test_id.dart';
import 'statement_pending_labels.dart';

/// Pending waivers and corrections on a flat statement, with the total after
/// approval so the debtor sees what will change.
class StatementPendingChanges extends StatelessWidget {
  const StatementPendingChanges({
    super.key,
    required this.changes,
    this.totalAfter,
  });

  final List<StatementPendingChange> changes;
  final Decimal? totalAfter;

  @override
  Widget build(BuildContext context) => testId(
    'statement_pending_changes',
    Container(
      key: const Key('statement_pending_changes'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Onay bekleyen değişiklikler',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final change in changes)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${statementPendingKindLabel(change.kind)} · '
                '${change.period}: ${formatTry(change.amount)}'
                '${change.estimatedReduction > Decimal.zero ? ' (onayda -${formatTry(change.estimatedReduction)})' : ''}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          if (totalAfter case final after?) ...[
            const SizedBox(height: 4),
            testId(
              'statement_pending_total_after',
              Text(
                key: const Key('statement_pending_total_after'),
                'Onay sonrası toplam (en fazla): ${formatTry(after)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
