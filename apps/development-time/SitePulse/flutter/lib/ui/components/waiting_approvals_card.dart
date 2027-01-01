import 'package:flutter/material.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../l10n/app_strings.dart';
import '../../testing/test_id.dart';

import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';

import '../payments/advance_exit_settlement_queue.dart';
import '../payments/finance_hub_page.dart';
import '../payments/payment_reassignment_page.dart';
import '../payments/seller_pays_override_queue.dart';
import 'app_fullscreen_page.dart';
import 'year_close/fiscal_year_page.dart';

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
  'PAYMENT_REASSIGNMENTS': ('Ödeme aktarım talepleri', null),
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
    this.fiscalYears,
    this.includeAssemblyDecision = false,
  });

  final String siteName;
  final bool readOnly;
  final PaymentsPhase3Repository? repository;

  /// Reads the years whose assembly decision waits for this manager.
  final FiscalYearRepository? fiscalYears;
  final bool includeAssemblyDecision;

  @override
  State<WaitingApprovalsCard> createState() => _WaitingApprovalsCardState();
}

class _WaitingApprovalsCardState extends State<WaitingApprovalsCard> {
  late Future<({List<WaitingApproval> approvals, List<int> decisionYears})>
  _future = _load();

  Future<({List<WaitingApproval> approvals, List<int> decisionYears})>
  _load() async {
    try {
      final approvals =
          (await (widget.repository ?? RepositoryRegistry.paymentsPhase3())
                  .waitingApprovals())
              .where((row) => _queues.containsKey(row.queue))
              .toList();
      var decisionYears = const <int>[];
      if (widget.includeAssemblyDecision) {
        try {
          final years =
              await (widget.fiscalYears ?? RepositoryRegistry.fiscalYears())
                  .fiscalYearTimeline();
          decisionYears = [
            for (final year in years)
              if (year.isAudited) year.year,
          ];
        } catch (error) {
          AppLogger.warn(
            'Assembly decisions waiting could not be read: $error',
            tag: 'Approvals',
          );
        }
      }
      return (approvals: approvals, decisionYears: decisionYears);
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
    } else if (queue == 'PAYMENT_REASSIGNMENTS') {
      await AppFullscreenPage.push<void>(
        context: context,
        builder: (_) =>
            PaymentReassignmentQueuePage(repository: widget.repository),
      );
    } else {
      await AdvanceExitSettlementQueuePage.open(context);
    }
    if (mounted) _reload();
  }

  Future<void> _openAssembly(int year) async {
    await AppFullscreenPage.push<void>(
      context: context,
      builder: (_) => FiscalYearPage(
        role: widget.readOnly ? UserRole.auditor : UserRole.siteManager,
        canRecordAssemblyDecision: !widget.readOnly,
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<
        ({List<WaitingApproval> approvals, List<int> decisionYears})
      >(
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
          final data = snapshot.data;
          final waiting = [
            for (final row in data?.approvals ?? const <WaitingApproval>[]) row,
          ];
          final decisionYears = data?.decisionYears ?? const <int>[];
          if (waiting.isEmpty && decisionYears.isEmpty) {
            return const SizedBox.shrink();
          }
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
                  if (decisionYears.isNotEmpty)
                    testId(
                      'waiting_approval_assembly',
                      ListTile(
                        key: const Key('waiting_approval_assembly'),
                        title: const Text('Genel kurul kararı'),
                        subtitle: Text(
                          decisionYears.map((year) => '$year').join(', '),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SpStatusBadge(
                              label: '${decisionYears.length}',
                              tone: SpTone.warning,
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                        onTap: () => _openAssembly(decisionYears.first),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
}
