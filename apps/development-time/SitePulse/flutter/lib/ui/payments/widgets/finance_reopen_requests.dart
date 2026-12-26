import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../components/audit_labels.dart';
import '../../components/dues/reopen_status_widgets.dart';
import '../../components/sp_dialog_pages.dart';
import 'finance_hub_widgets.dart';

typedef FinanceRequestsData = (
  List<VirmanRequestItem>,
  List<DisputeItem>,
  List<PeriodReopenRequest>,
  Map<String, ReopenImpact>,
);

/// What the requests tab shows. Resident requests are the manager's; the
/// auditor only decides reopens.
Future<FinanceRequestsData> loadRequests(
  PaymentsPhase3Repository repository, {
  required bool manage,
}) async {
  final virman = manage
      ? await repository.siteVirmanRequests()
      : <VirmanRequestItem>[];
  final disputes = manage
      ? await repository.siteDisputes()
      : <DisputeItem>[];
  final reopens = await repository.periodReopenRequests();
  final impacts = await loadReopenImpacts(repository, reopens);
  return (virman, disputes, reopens, impacts);
}

/// The preview of each waiting request's effect, keyed by request id.
Future<Map<String, ReopenImpact>> loadReopenImpacts(
  PaymentsPhase3Repository repository,
  List<PeriodReopenRequest> requests,
) async {
  final impacts = <String, ReopenImpact>{};
  for (final r in requests.where((r) => r.isPending)) {
    try {
      impacts[r.id] = await repository.reopenImpact(
        r.periodId,
        includeLaterMonths: r.additionalPeriodIds.isNotEmpty,
      );
    } catch (error, stackTrace) {
      // The request stays decidable without the preview.
      AppLogger.warn(
        'Reopen impact preview failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
  return impacts;
}

/// The reason a rejection must carry (#1839); null when the approver backs out.
Future<String?> askReopenRejectionReason(BuildContext context) =>
    showSpTextPrompt(
      context: context,
      title: 'Yeniden açma talebini reddet',
      label: 'Ret gerekçesi',
      message: 'Gerekçe, talebi gönderen kişiye gösterilir.',
      submitLabel: 'Reddet',
    );

String _requester(PeriodReopenRequest r) {
  final name = r.requestedByName ?? accessActorLabel(r.requestedBy);
  final role = r.requestedByRole;
  return role == null ? name : '$name (${auditEnumLabel(role)})';
}

String _title(PeriodReopenRequest r) =>
    'Dönem ${r.periodName ?? r.periodId} · ${_requester(r)}';

/// A waiting request: who asked, why, and what reopening affects.
class PendingReopenRow extends StatelessWidget {
  const PendingReopenRow({
    super.key,
    required this.request,
    required this.impact,
    required this.tone,
    required this.actions,
  });

  final PeriodReopenRequest request;
  final ReopenImpact? impact;
  final SpTone tone;
  final List<FinanceHubAction> actions;

  @override
  Widget build(BuildContext context) => FinanceHubRow(
    id: 'reopen_request_${request.id}',
    title: _title(request),
    subtitle: [
      request.reason,
      if (impact case final impact?) reopenImpactSummary(impact),
    ].join('\n'),
    badge: SpStatusBadge(
      label: recordStatusLabel(request.status),
      tone: tone,
    ),
    actions: actions,
  );
}

/// The latest decided requests, so a decision does not vanish (#1839).
class DecidedReopenRequests extends StatelessWidget {
  const DecidedReopenRequests({
    super.key,
    required this.requests,
    required this.toneOf,
  });

  final List<PeriodReopenRequest> requests;
  final SpTone Function(String status) toneOf;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: AppSpacing.lg),
      Text(
        'Karara bağlanan yeniden açma talepleri',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: AppSpacing.sm),
      for (final r in requests)
        FinanceHubRow(
          id: 'reopen_decided_${r.id}',
          title: _title(r),
          subtitle: [
            r.reason,
            if (r.decidedBy != null)
              'Karar: ${accessActorLabel(r.decidedBy!)}',
            if (r.decisionNote != null) 'Karar notu: ${r.decisionNote}',
          ].join('\n'),
          badge: SpStatusBadge(
            label: recordStatusLabel(r.status),
            tone: toneOf(r.status),
          ),
        ),
    ],
  );
}
