import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../testing/test_id.dart';
import 'receipt_actions.dart';

/// Everything needed to check a receipt and hand it over: date, flat, channel,
/// covered months, the linked bank statement line and the PDF.
class ReceiptDetailBody extends StatelessWidget {
  const ReceiptDetailBody({
    super.key,
    required this.receipt,
    this.settledPeriods = const [],
    this.cancellation,
  });

  final PaymentReceiptDto receipt;

  /// Months of the ledger entry, shown when the receipt stores no breakdown.
  final List<String> settledPeriods;
  final String? cancellation;

  static final _date = DateFormat('dd.MM.yyyy');

  @override
  Widget build(BuildContext context) {
    final line = receipt.bankLine;
    final heading = Theme.of(context).textTheme.titleMedium;
    return testId(
      'receipt_detail',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (cancellation != null) Text(cancellation!, style: heading),
          Card(
            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Makbuz bilgileri', style: heading),
                  const SizedBox(height: 4),
                  Text(
                    '${receipt.payerName} · ${formatTry(receipt.totalAmount)}',
                  ),
                  Text('Tarih: ${_date.format(receipt.issuedAt.toLocal())}'),
                  if (receipt.valueDate case final value?)
                    Text('Valör tarihi: ${_date.format(value)}'),
                  Text('Daire: ${receipt.unitLabel ?? receipt.unitId}'),
                  Text('Kanal: ${receipt.channel.label}'),
                  if (receipt.channelReference case final reference?)
                    Text('Banka referansı: $reference'),
                ],
              ),
            ),
          ),
          Card(
            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Dağıtım', style: heading),
                  const SizedBox(height: 4),
                  if (receipt.allocationBreakdown.isEmpty &&
                      settledPeriods.isNotEmpty)
                    Text('Mahsup edilen aylar: ${settledPeriods.join(', ')}'),
                  for (final item in receipt.allocationBreakdown)
                    Text(
                      '${item.period} · Anapara: ${formatTry(item.principalPaid)} · '
                      'Gecikme: ${formatTry(item.penaltyPaid)}',
                    ),
                  Text(
                    'Anapara toplamı: ${formatTry(receipt.allocatedPrincipal)} · '
                    'Gecikme toplamı: ${formatTry(receipt.allocatedPenalty)}',
                  ),
                  Text('Avans: ${formatTry(receipt.allocatedAdvance)}'),
                ],
              ),
            ),
          ),
          if (line != null) ...[
            Card(
              margin: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Banka ekstre satırı', style: heading),
                    Text(
                      '${_date.format(line.date)} · ${formatTry(line.amount)}',
                    ),
                    Text(line.description),
                    if (line.senderName case final sender?)
                      Text('Gönderen: $sender'),
                    if (line.senderIban case final iban?)
                      Text('Gönderen IBAN: $iban'),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          testId(
            'receipt_detail_pdf',
            OutlinedButton.icon(
              key: const Key('receipt_detail_pdf'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Makbuz PDF indir'),
              onPressed: () =>
                  downloadReceiptPdf(context, receipt.receiptNumber),
            ),
          ),
        ],
      ),
    );
  }
}
