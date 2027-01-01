import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../testing/test_id.dart';
import '../audit_labels.dart';
import 'closing_pack_download.dart';

/// One closing version of a month: its figures, what changed and its pack.
class ClosingHistoryEntry extends StatelessWidget {
  const ClosingHistoryEntry({
    super.key,
    required this.current,
    required this.previous,
    required this.periodId,
    required this.periodName,
    required this.repository,
  });

  final PeriodSnapshot current;
  final PeriodSnapshot? previous;
  final String periodId;
  final String periodName;
  final PaymentsPhase3Repository repository;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'v${current.version} · ${accessActorLabel(current.closedBy)} · ${DateFormat('dd.MM.yyyy HH:mm').format(current.closedAtLocal ?? current.closedAt.toLocal())}',
      ),
      Text(
        'Tahakkuk: ${formatTry(current.accrued)} · Tahsilat: ${formatTry(current.collected)} · Açık: ${formatTry(current.outstanding)} · Düzeltme: ${formatTry(current.corrections)}',
      ),
      if (current.changeNote != null)
        testId(
          'closed_period_change_note_v${current.version}',
          Text('Ne değişti: ${current.changeNote}'),
        ),
      if (previous != null)
        Text(
          'v${previous!.version} farkı: Tahakkuk ${formatTry(current.accrued - previous!.accrued)} · Tahsil ${formatTry(current.collected - previous!.collected)} · Açık ${formatTry(current.outstanding - previous!.outstanding)} · Düzeltme ${formatTry(current.corrections - previous!.corrections)}',
        ),
      testId(
        'closing_pack_download_v${current.version}',
        TextButton.icon(
          onPressed: () => downloadClosingPack(
            context,
            repository: repository,
            periodId: periodId,
            periodName: periodName,
            version: current.version,
          ),
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: Text('Kapanış paketi v${current.version} (PDF)'),
        ),
      ),
      const SizedBox(height: 12),
    ],
  );
}
