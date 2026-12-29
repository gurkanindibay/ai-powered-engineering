import 'package:flutter/material.dart';

import '../features/finance_operations/finance_workflow.dart';
import 'advance_exit_settlement_queue.dart';
import 'payment_reassignment_page.dart';
import 'seller_pays_override_queue.dart';

/// Entry points for approval queues in the finance desk.
class FinanceApprovalQueueActions extends StatelessWidget {
  final bool accountant;
  final List<Widget> extraActions;

  const FinanceApprovalQueueActions({
    super.key,
    this.accountant = false,
    this.extraActions = const [],
  });

  @override
  Widget build(BuildContext context) => financeActions([
    if (!accountant)
      financeAction(
        'finance_seller_pays_queue',
        'Satıcı öder talepleri',
        () => SellerPaysOverrideQueuePage.open(context),
      ),
    financeAction(
      'finance_advance_exit_queue',
      'Çıkış avans talepleri',
      () => AdvanceExitSettlementQueuePage.open(context),
    ),
    financeAction(
      'finance_payment_reassignment_queue',
      'Ödeme aktarım talepleri',
      () => PaymentReassignmentQueuePage.open(context),
    ),
    ...extraActions,
  ]);
}
