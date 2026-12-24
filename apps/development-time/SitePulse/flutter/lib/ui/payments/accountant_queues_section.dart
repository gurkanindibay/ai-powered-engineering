import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';

import '../../repository_registry.dart';
import '../../testing/test_id.dart';

/// The accountant's daily queues: recent payments, unmatched bank lines and
/// overdue flats.
/// Reminders, cases and plans stay with the site manager.
class AccountantQueuesSection extends StatelessWidget {
  const AccountantQueuesSection({
    super.key,
    required this.collections,
    this.payments,
  });

  static const _recentLimit = 10;

  final PaymentsPhase3Repository collections;
  final PaymentsRepository? payments;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _Queue(
        id: 'queue_recent_payments',
        title: 'Son ödemeler',
        empty: 'Kayıtlı ödeme yok.',
        load: () async {
          final stream = await (payments ?? RepositoryRegistry.payments())
              .paymentStream(query: const {});
          if (stream == null) throw StateError('Payment stream unavailable');
          final newest = [...stream.entries]
            ..sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
          return [
            for (final entry in newest.take(_recentLimit))
              (
                '${entry.unitLabel ?? entry.payerName} · '
                    '${formatTry(entry.isReversal ? -entry.amount : entry.amount)}',
                [
                  ?paymentCancellationLabel(entry, stream.entries),
                  DateFormat('dd.MM.yyyy').format(entry.paymentDate.toLocal()),
                  entry.payerName,
                  ?entry.receiptNumber,
                ].join(' · '),
              ),
          ];
        },
      ),
      const SizedBox(height: AppSpacing.lg),
      _Queue(
        id: 'queue_bank_exceptions',
        title: 'Banka eşleştirme istisnaları',
        empty: 'Bekleyen banka satırı yok.',
        load: () async => [
          for (final item
              in await (payments ?? RepositoryRegistry.payments())
                  .openBankLines())
            (
              '${item.transaction.senderName} · '
                  '${formatTry(item.transaction.amount)}',
              '${item.matchedUnitDesc} · ${item.transaction.description}',
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.lg),
      _Queue(
        id: 'queue_overdue_units',
        title: 'Geciken daireler',
        empty: 'Geciken daire yok.',
        note: 'Hatırlatma, takip dosyası ve ödeme planı işlemlerini site '
            'yöneticisi yapar.',
        load: () async => [
          for (final row in (await collections.collectionsWorkspace()).rows)
            if (row.overdueOutstanding.sign > 0)
              (
                '${row.unitLabel} · ${row.residentName} · '
                    '${formatTry(row.overdueOutstanding)}',
                _followUp(row),
              ),
        ],
      ),
    ],
  );

  static String _followUp(CollectionsDebtorRow row) => [
    '${row.oldestDaysOverdue} gün gecikme',
    row.lastReminderOn == null
        ? 'hatırlatma yok'
        : 'son hatırlatma ${row.lastReminderOn}',
    if (row.caseId != null) 'takip dosyası açık',
    if (row.planId != null) 'ödeme planı var',
  ].join(' · ');
}

class _Queue extends StatefulWidget {
  const _Queue({
    required this.id,
    required this.title,
    required this.empty,
    required this.load,
    this.note,
  });

  final String id;
  final String title;
  final String empty;
  final String? note;
  final Future<List<(String, String)>> Function() load;

  @override
  State<_Queue> createState() => _QueueState();
}

class _QueueState extends State<_Queue> {
  late Future<List<(String, String)>> _items = _load();

  Future<List<(String, String)>> _load() async {
    try {
      return await widget.load();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accountant queue request failed',
        tag: 'Payments',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) => testId(
    widget.id,
    FutureBuilder<List<(String, String)>>(
      future: _items,
      builder: (context, snapshot) {
        final items = snapshot.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              items == null
                  ? widget.title
                  : '${widget.title} (${items.length})',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (widget.note case final note?) Text(note),
            if (snapshot.hasError) ...[
              const Text('Liste yüklenemedi.'),
              TextButton(
                onPressed: () => setState(() {
                  _items = _load();
                }),
                child: const Text('Tekrar dene'),
              ),
            ] else if (items == null)
              const LinearProgressIndicator()
            else if (items.isEmpty)
              Text(widget.empty),
            for (final (title, subtitle) in items ?? const <(String, String)>[])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(title),
                subtitle: Text(subtitle),
              ),
          ],
        );
      },
    ),
  );
}
