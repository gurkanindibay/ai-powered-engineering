import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../testing/test_id.dart';
import '../audit_labels.dart';
import 'closing_history_entry.dart';

bool _covers(PeriodReopenRequest request, String periodId) =>
    request.periodId == periodId ||
    request.additionalPeriodIds.contains(periodId);

String _when(DateTime? at) =>
    at == null ? '' : DateFormat('dd.MM.yyyy HH:mm').format(at.toLocal());

/// What an approval would touch, in one line for the approver (#1839).
String reopenImpactSummary(ReopenImpact impact) {
  final months = impact.coveredPeriods.map((p) => p.periodKey).join(', ');
  final units = impact.affectedUnitCount == 0
      ? 'gönderilmiş hesap özeti değişecek daire yok'
      : 'hesap özeti değişebilecek ${impact.affectedUnitCount} daire '
            '(${impact.affectedUnits.map((u) => u.unitNumber).join(', ')})';
  return 'Etki: $months yeniden açılır; $units.';
}

/// The accountant's reopen request on a closed month (#1744): the waiting
/// request with its reason and withdraw, or the request button. A site has one
/// pending request at a time, so the button is hidden while any is waiting.
class ReopenRequestStatus extends StatelessWidget {
  const ReopenRequestStatus({
    super.key,
    required this.periodId,
    required this.pending,
    this.decided = const [],
    required this.onRequest,
    required this.onWithdraw,
  });

  final String periodId;
  final List<PeriodReopenRequest> pending;

  /// Decided requests; the latest one for this month shows a rejection.
  final List<PeriodReopenRequest> decided;
  final VoidCallback onRequest;
  final void Function(PeriodReopenRequest request) onWithdraw;

  @override
  Widget build(BuildContext context) {
    final own = pending.where((r) => _covers(r, periodId)).firstOrNull;
    if (own == null) {
      final other = pending.firstOrNull;
      if (other != null) {
        return testId(
          'closed_period_reopen_other_pending',
          Text(
            '${other.periodName ?? 'Başka bir ay'} için bekleyen bir yeniden '
            'açma isteği var. Karar verilince yeni istek gönderebilirsiniz.',
          ),
        );
      }
      final last = decided
          .where((r) => _covers(r, periodId))
          .fold(
            null,
            (PeriodReopenRequest? a, r) =>
                a == null ||
                    (r.decidedAt ?? DateTime(0)).isAfter(
                      a.decidedAt ?? DateTime(0),
                    )
                ? r
                : a,
          );
      final button = testId(
        'closed_period_request_reopen',
        OutlinedButton.icon(
          onPressed: onRequest,
          icon: const Icon(Icons.lock_open_outlined),
          label: const Text('Yeniden açma iste'),
        ),
      );
      if (last == null || last.status != 'REJECTED') return button;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          testId(
            'closed_period_reopen_rejected',
            Text(
              'Son yeniden açma talebi reddedildi'
              '${last.decidedBy == null ? '' : ' · ${accessActorLabel(last.decidedBy!)}'}'
              '${last.decisionNote == null ? '' : ' · Gerekçe: ${last.decisionNote}'}',
            ),
          ),
          button,
        ],
      );
    }
    return testId(
      'closed_period_reopen_pending',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SpStatusBadge(label: 'AÇMA BEKLİYOR', tone: SpTone.warning),
          Text('Neden: ${own.reason}'),
          Text(
            'İstek: ${_when(own.requestedAt)} · Karar: denetçi, denetçi yoksa '
            'site yöneticisi',
          ),
          if (own.requestedByCaller)
            testId(
              'closed_period_reopen_withdraw',
              TextButton(
                onPressed: () => onWithdraw(own),
                child: const Text('İsteği geri çek'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Why a month is being corrected and what it held before (#1745): the
/// approved reopen request and the earlier closing records.
class ReopenedMonthRecord extends StatefulWidget {
  const ReopenedMonthRecord({
    super.key,
    required this.periodId,
    required this.periodName,
    required this.repository,
    this.onCloseAgain,
  });

  final String periodId;
  final String periodName;
  final PaymentsPhase3Repository repository;

  /// Opens the month close wizard directly from the approved reopen record.
  final VoidCallback? onCloseAgain;

  @override
  State<ReopenedMonthRecord> createState() => _ReopenedMonthRecordState();
}

class _ReopenedMonthRecordState extends State<ReopenedMonthRecord> {
  late Future<(PeriodReopenRequest?, List<PeriodSnapshot>)> _record = _load();

  Future<(PeriodReopenRequest?, List<PeriodSnapshot>)> _load() async {
    try {
      final (requests, snapshots) = await (
        widget.repository.periodReopenRequests(status: 'APPROVED'),
        widget.repository.billingPeriodSnapshots(widget.periodId),
      ).wait;
      final approved =
          requests.where((r) => _covers(r, widget.periodId)).toList()..sort(
            (a, b) => (b.requestedAt ?? DateTime(0)).compareTo(
              a.requestedAt ?? DateTime(0),
            ),
          );
      return (approved.firstOrNull, snapshots);
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Reopened month record request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<(PeriodReopenRequest?, List<PeriodSnapshot>)>(
    future: _record,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(() {
            _record = _load();
          }),
          child: const Text('Yeniden açma kaydı yüklenemedi. Tekrar dene'),
        );
      }
      final record = snapshot.data;
      if (record == null) return const SizedBox.shrink();
      final (request, history) = record;
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (request != null)
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  testId(
                    'reopened_month_approval',
                    Text(
                      'Yeniden açma onaylandı'
                      '${request.decidedBy == null ? '' : ' · Onaylayan: ${accessActorLabel(request.decidedBy!)}'}'
                      ' · Neden: ${request.reason}',
                    ),
                  ),
                  if (widget.onCloseAgain != null)
                    testId(
                      'reopened_month_close_again',
                      OutlinedButton.icon(
                        key: const Key('reopened_month_close_again'),
                        onPressed: widget.onCloseAgain,
                        icon: const Icon(Icons.lock_outline, size: 16),
                        label: const Text('Yeniden kapat'),
                      ),
                    ),
                ],
              ),
            if (history.isNotEmpty) ...[
              Text(
                'Kapanış geçmişi',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (var i = history.length - 1; i >= 0; i--)
                ClosingHistoryEntry(
                  current: history[i],
                  previous: i > 0 ? history[i - 1] : null,
                  periodId: widget.periodId,
                  periodName: widget.periodName,
                  repository: widget.repository,
                ),
            ],
          ],
        ),
      );
    },
  );
}
