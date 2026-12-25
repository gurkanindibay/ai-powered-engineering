import 'package:flutter/material.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../l10n/app_strings.dart';
import '../../testing/test_id.dart';
import '../payments/advance_exit_settlement_queue.dart';
import '../payments/finance_hub_page.dart';
import '../payments/seller_pays_override_queue.dart';
import 'app_fullscreen_page.dart';

/// Queue name and the finance desk section that decides it; a null section has
/// its own page.
const Map<String, (String, FinanceSection?)> _queues = {
  'EXPENSE_INVOICES': ('Gider faturaları', FinanceSection.expenses),
  'ADJUSTMENTS': ('Vazgeçme ve silme talepleri', FinanceSection.collections),
  'CORRECTIONS': ('Tahakkuk düzeltmeleri', FinanceSection.corrections),
  'PERIOD_REOPENS': ('Dönem yeniden açma talepleri', FinanceSection.requests),
  'VIRMAN_REQUESTS': ('Virman talepleri', FinanceSection.requests),
  'DISPUTES': ('Borç itirazları', FinanceSection.requests),
  'PAYMENT_PLANS': ('Ödeme planı talepleri', FinanceSection.collections),
  'SELLER_PAYS_OVERRIDES': ('Satıcı öder talepleri', null),
  'ADVANCE_EXIT_SETTLEMENTS': ('Çıkış avans talepleri', null),
};

/// "Waiting for your approval" on an approver's home (#1863): a count per queue
/// of what others asked for, each opening where it is decided. Hidden when
/// nothing waits. [readOnly] opens the auditor's view of the finance desk.
class WaitingApprovalsCard extends StatefulWidget {
  const WaitingApprovalsCard({
    super.key,
    required this.siteName,
    this.readOnly = false,
    this.repository,
  });

  final String siteName;
  final bool readOnly;
  final PaymentsPhase3Repository? repository;

  @override
  State<WaitingApprovalsCard> createState() => _WaitingApprovalsCardState();
}

class _WaitingApprovalsCardState extends State<WaitingApprovalsCard> {
  late Future<List<WaitingApproval>> _future = _load();

  Future<List<WaitingApproval>> _load() async {
    try {
      return await (widget.repository ?? RepositoryRegistry.paymentsPhase3())
          .waitingApprovals();
    } catch (error) {
      AppLogger.warn(
        'Waiting approvals could not be read: $error',
        tag: 'Approvals',
      );
      rethrow;
    }
  }

  void _reload() => setState(() {
    _future = _load();
  });

  Future<void> _open(String queue) async {
    final section = _queues[queue]?.$2;
    if (section != null) {
      await AppFullscreenPage.push<Object?>(
        context: context,
        builder: (_) => FinanceHubPage(
          siteName: widget.siteName,
          initialSection: section,
          readOnly: widget.readOnly,
        ),
      );
    } else if (queue == 'SELLER_PAYS_OVERRIDES') {
      await SellerPaysOverrideQueuePage.open(context);
    } else {
      await AdvanceExitSettlementQueuePage.open(context);
    }
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<WaitingApproval>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Onay bekleyen talepler okunamadı. '
                '${AppStrings.userErrorMessage(snapshot.error)}',
              ),
              testId(
                'waiting_approvals_retry',
                TextButton(
                  key: const Key('waiting_approvals_retry'),
                  onPressed: _reload,
                  child: const Text('Yeniden dene'),
                ),
              ),
            ],
          ),
        );
      }
      final waiting = [
        for (final row in snapshot.data ?? const <WaitingApproval>[])
          if (_queues.containsKey(row.queue)) row,
      ];
      if (waiting.isEmpty) return const SizedBox.shrink();
      return testId(
        'waiting_approvals_card',
        Card(
          margin: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: Text(
                  'Onayınızı bekleyenler',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final row in waiting)
                testId(
                  'waiting_approval_${row.queue.toLowerCase()}',
                  ListTile(
                    key: Key('waiting_approval_${row.queue.toLowerCase()}'),
                    title: Text(_queues[row.queue]!.$1),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SpStatusBadge(
                          label: '${row.count}',
                          tone: SpTone.warning,
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    onTap: () => _open(row.queue),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
