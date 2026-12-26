import 'package:flutter/material.dart';

import '../features/finance_operations/finance_workflow.dart';
import 'advance_exit_settlement_queue.dart';
import 'payment_reassignment_page.dart';
import 'seller_pays_override_queue.dart';

/// Entry points for manager approval queues in the finance desk.
class FinanceApprovalQueueActions extends StatelessWidget {
  const FinanceApprovalQueueActions({super.key});

  @override
  Widget build(BuildContext context) => financeActions([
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
  ]);
}
