import 'package:flutter/material.dart';

import '../../testing/test_id.dart';

import 'package:sitepulse/repository_registry.dart';

import '../features/finance_operations/finance_workflow.dart';
import 'advance_exit_settlement_queue.dart';
import 'payment_reassignment_page.dart';
import 'seller_pays_override_queue.dart';

/// Entry points for approval queues in the finance desk.
class FinanceApprovalQueueActions extends StatefulWidget {
  final bool accountant;
  final List<Widget> extraActions;

  /// Opens the accrual corrections queue when the caller has a page to push.
  final Future<void> Function()? onOpenCorrections;

  /// Hides the heading and all controls when no queue has a waiting request.
  final bool hideWhenEmpty;

  /// Shows the counted "waiting requests" heading above the actions.
  final bool showHeading;

  const FinanceApprovalQueueActions({
    super.key,
    this.accountant = false,
    this.extraActions = const [],
    this.onOpenCorrections,
    this.hideWhenEmpty = false,
    this.showHeading = false,
  });

  @override
  State<FinanceApprovalQueueActions> createState() =>
      _FinanceApprovalQueueActionsState();
}

class _FinanceApprovalQueueActionsState
    extends State<FinanceApprovalQueueActions> {
  Map<String, int> _counts = const {};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await RepositoryRegistry.paymentsPhase3().waitingApprovals();
      if (!mounted) return;
      setState(() {
        _counts = {for (final row in rows) row.queue: row.count};
        _loaded = true;
      });
    } catch (_) {
      // Counts are optional: keep the navigation actions usable.
    }
  }

  String _label(String base, List<String> queues) {
    final count = queues.fold<int>(0, (sum, q) => sum + (_counts[q] ?? 0));
    return count > 0 ? '$base ($count)' : base;
  }

  @override
  Widget build(BuildContext context) {
    final total = [
      'SELLER_PAYS_OVERRIDES',
      'ADVANCE_EXIT_SETTLEMENTS',
      'PAYMENT_REASSIGNMENTS',
      if (widget.accountant) 'CORRECTIONS',
    ].fold<int>(0, (sum, q) => sum + (_counts[q] ?? 0));
    if (widget.hideWhenEmpty && _loaded && total == 0) {
      return const SizedBox.shrink();
    }
    final actions = financeActions([
      if (!widget.accountant)
        financeAction(
          'finance_seller_pays_queue',
          _label('Satıcı öder talepleri', const ['SELLER_PAYS_OVERRIDES']),
          () async {
            await SellerPaysOverrideQueuePage.open(context);
            await _load();
          },
        ),
      financeAction(
        'finance_advance_exit_queue',
        _label('Çıkış avans talepleri', const ['ADVANCE_EXIT_SETTLEMENTS']),
        () async {
          await AdvanceExitSettlementQueuePage.open(context);
          await _load();
        },
      ),
      financeAction(
        'finance_payment_reassignment_queue',
        _label('Ödeme aktarım talepleri', const ['PAYMENT_REASSIGNMENTS']),
        () async {
          await PaymentReassignmentQueuePage.open(context);
          await _load();
        },
      ),
      if (widget.accountant && widget.onOpenCorrections != null)
        financeAction(
          'finance_corrections_queue',
          _label('Tahakkuk düzeltmeleri', const ['CORRECTIONS']),
          () async {
            await widget.onOpenCorrections!();
            await _load();
          },
        ),
      ...widget.extraActions,
    ]);
    if (!widget.showHeading) return actions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          total > 0
              ? 'Onayınızı bekleyenler ($total)'
              : 'Onayınızı bekleyenler',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        testId('finance_approval_queue_actions', actions),
      ],
    );
  }
}
