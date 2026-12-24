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

/// Read-only trace of the site's payments: channel, bank reference, payer,
/// settled months and the receipt.
class PaymentTraceSection extends StatefulWidget {
  const PaymentTraceSection({super.key, this.repository});

  final PaymentsRepository? repository;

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
          for (final entry in entries ?? const <PaymentEntryDto>[])
            _row(context, entry, paymentCancellationLabel(entry, entries!)),
        ],
      );
    },
  );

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
                  onPressed: () =>
                      _openReceipt(entry.receiptNumber!, cancellation),
                  child: Text(entry.receiptNumber!),
                ),
              ),
      ),
    ),
  );

  Future<void> _openReceipt(String number, String? cancellation) =>
      AppFullscreenPage.push<void>(
    context: context,
    builder: (_) => AppFullscreenPage(
      title: 'Makbuz',
      subtitle: number,
      child: FutureBuilder<PaymentReceiptDto?>(
        future: _repository.financeReceipt(number),
        builder: (context, snapshot) {
          final receipt = snapshot.data;
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (receipt == null) return const Text('Makbuz yüklenemedi.');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (cancellation != null)
                Text(
                  cancellation,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              Text('${receipt.payerName} · ${formatTry(receipt.totalAmount)}'),
              if (receipt.channelReference case final reference?)
                Text('Banka referansı: $reference'),
              for (final item in receipt.allocationBreakdown)
                Text(
                  '${item.period} · Anapara: ${formatTry(item.principalPaid)} · '
                  'Gecikme: ${formatTry(item.penaltyPaid)}',
                ),
              Text('Avans: ${formatTry(receipt.allocatedAdvance)}'),
            ],
          );
        },
      ),
    ),
  );
}
