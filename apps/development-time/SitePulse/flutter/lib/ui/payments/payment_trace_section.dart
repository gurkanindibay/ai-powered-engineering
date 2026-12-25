import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';

import '../../repository_registry.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import 'receipt_detail_body.dart';

/// Whether [entry] was paid on [day] (local calendar date).
bool isPaidOn(PaymentEntryDto entry, DateTime day) =>
    DateUtils.isSameDay(entry.paymentDate.toLocal(), day);

/// Read-only trace of the site's payments: channel, bank reference, payer,
/// settled months and the receipt.
class PaymentTraceSection extends StatefulWidget {
  const PaymentTraceSection({
    super.key,
    this.repository,
    this.today,
    this.onLoaded,
  });

  final PaymentsRepository? repository;

  /// Overridable clock for tests.
  final DateTime? today;

  /// Called with the loaded entries, so a summary need not fetch them again.
  final ValueChanged<List<PaymentEntryDto>>? onLoaded;

  @override
  State<PaymentTraceSection> createState() => _PaymentTraceSectionState();
}

class _PaymentTraceSectionState extends State<PaymentTraceSection> {
  late Future<List<PaymentEntryDto>> _entries = _load();

  PaymentsRepository get _repository =>
      widget.repository ?? RepositoryRegistry.payments();

  Future<List<PaymentEntryDto>> _load() async {
    try {
      final stream = await _repository.paymentStream(query: const {});
      final entries = [...?stream?.entries];
      entries.sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
      widget.onLoaded?.call(entries);
      return entries;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Payment trace request failed',
        tag: 'Payments',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<PaymentEntryDto>>(
    future: _entries,
    builder: (context, snapshot) {
      final entries = snapshot.data;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Ödemeler / Makbuzlar',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (snapshot.hasError) ...[
            const Text('Ödemeler yüklenemedi.'),
            TextButton(
              onPressed: () => setState(() {
                _entries = _load();
              }),
              child: const Text('Tekrar dene'),
            ),
          ] else if (entries == null)
            const LinearProgressIndicator()
          else if (entries.isEmpty)
            const Text('Kayıtlı ödeme yok.'),
          if (entries != null) ..._groups(context, entries),
        ],
      );
    },
  );

  List<Widget> _groups(BuildContext context, List<PaymentEntryDto> entries) {
    final day = widget.today ?? DateTime.now();
    Iterable<Widget> group(String title, Iterable<PaymentEntryDto> items) => [
      if (items.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Text(
            '$title (${items.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final entry in items)
          _row(context, entry, paymentCancellationLabel(entry, entries)),
      ],
    ];
    return [
      ...group('Bugün', entries.where((e) => isPaidOn(e, day))),
      ...group('Önceki ödemeler', entries.where((e) => !isPaidOn(e, day))),
    ];
  }

  Widget _row(
    BuildContext context,
    PaymentEntryDto entry,
    String? cancellation,
  ) => testId(
    'payment_trace_${entry.id}',
    Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ListTile(
        title: Text(
          '${entry.unitLabel ?? entry.unitId} · ${entry.payerName} · '
          '${formatTry(entry.isReversal ? -entry.amount : entry.amount)}',
        ),
        subtitle: Text(
          [
            ?cancellation,
            DateFormat('dd.MM.yyyy').format(entry.paymentDate.toLocal()),
            entry.channel.label,
            if (entry.externalReference case final reference?)
              'Banka referansı: $reference',
            if (entry.settledPeriods.isNotEmpty)
              'Mahsup: ${entry.settledPeriods.join(', ')}',
          ].join(' · '),
        ),
        trailing: entry.receiptNumber == null
            ? null
            : testId(
                'payment_receipt_${entry.id}',
                TextButton(
                  key: Key('payment_receipt_${entry.id}'),
                  onPressed: () => _openReceipt(entry, cancellation),
                  child: Text(entry.receiptNumber!),
                ),
              ),
      ),
    ),
  );

  Future<void> _openReceipt(PaymentEntryDto entry, String? cancellation) =>
      AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => AppFullscreenPage(
          title: 'Makbuz',
          subtitle: entry.receiptNumber!,
          child: FutureBuilder<PaymentReceiptDto?>(
            future: _repository.financeReceipt(entry.receiptNumber!),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final receipt = snapshot.data;
              if (receipt == null) return const Text('Makbuz yüklenemedi.');
              return ReceiptDetailBody(
                receipt: receipt,
                settledPeriods: entry.settledPeriods,
                cancellation: cancellation,
              );
            },
          ),
        ),
      );
}
