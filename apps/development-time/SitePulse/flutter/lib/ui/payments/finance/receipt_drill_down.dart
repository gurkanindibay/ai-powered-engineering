import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';

import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../../components/tr_formats.dart';
import '../../design_system/sp_feedback.dart';
import '../payment_reassignment_page.dart';
import '../receipt_actions.dart';
import 'finance_workflow.dart';

/// One receipt behind a ledger entry: who paid, through which channel, how it
/// was allocated, its verification code and the PDF.
class ReceiptDrillDown extends StatelessWidget {
  const ReceiptDrillDown({
    super.key,
    required this.receiptNumber,
    this.repository,
    this.canManage = false,
    this.canReadBankLines = false,
  });

  final String receiptNumber;
  final PaymentsRepository? repository;
  final bool canManage;
  final bool canReadBankLines;

  @override
  Widget build(BuildContext context) => FinanceDataPanel<PaymentReceiptDto?>(
    load: () => (repository ?? RepositoryRegistry.payments()).receipt(
      identifier: receiptNumber,
      // The server falls back to the signed-in site.
      siteId: '',
    ),
    builder: (context, receipt, _) {
      if (receipt == null) return const Text('Makbuz bulunamadı.');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.sm,
        children: [
          Text('${receipt.payerName} · ${formatTry(receipt.totalAmount)}'),
          Text(
            'Düzenlenme: ${DateFormat('dd.MM.yyyy HH:mm').format(receipt.issuedAt.toLocal())}',
          ),
          Text(
            'Kanal: ${PaymentChannel.fromCode(receipt.paymentChannel).label}',
          ),
          if (receipt.channelReference case final reference?) ...[
            Text('Banka / kanal referansı: $reference'),
            if (canReadBankLines)
              _LinkedBankLine(
                reference: reference,
                repository: repository ?? RepositoryRegistry.payments(),
              ),
          ],
          Text(
            'Ana para ${formatTry(receipt.allocatedPrincipal)} · '
            'Gecikme ${formatTry(receipt.allocatedPenalty)} · '
            'Avans ${formatTry(receipt.allocatedAdvance)}',
          ),
          for (final item in receipt.allocationBreakdown)
            Text(
              '${item.period} · ana para ${formatTry(item.principalPaid)} · '
              'gecikme ${formatTry(item.penaltyPaid)}',
            ),
          SelectableText('Doğrulama kodu: ${receipt.verificationHash}'),
          if (receipt.reassignmentStatus case final status?)
            Text(
              status == 'PENDING'
                  ? 'Aktarım onay bekliyor'
                  : 'Aktarım onaylandı',
            ),
          if (canManage &&
              receipt.receiptNumber.startsWith('TAH-') &&
              !receipt.cancelled &&
              receipt.reassignmentStatus == null)
            FinanceActionButton(
              id: 'finance_receipt_reassignment',
              label: 'Ödeme aktarımı iste',
              onPressed: () async {
                final sent = await PaymentReassignmentRequestPage.open(
                  context,
                  receipt,
                );
                if (sent == true && context.mounted) {
                  SpToast.success(context, 'Aktarım talebi onaya gönderildi.');
                }
              },
            ),
          FinanceActionButton(
            id: 'finance_receipt_pdf',
            label: 'PDF indir',
            onPressed: () => downloadReceiptPdf(context, receipt.receiptNumber),
          ),
        ],
      );
    },
  );
}

/// The bank statement line a receipt settled. Shown only to the roles the
/// server lets read the statement queue; others see the reference alone.
class _LinkedBankLine extends StatefulWidget {
  const _LinkedBankLine({required this.reference, required this.repository});

  final String reference;
  final PaymentsRepository repository;

  @override
  State<_LinkedBankLine> createState() => _LinkedBankLineState();
}

class _LinkedBankLineState extends State<_LinkedBankLine> {
  late final Future<ReconciliationQueueItem?> _line = _find();

  Future<ReconciliationQueueItem?> _find() async {
    try {
      final lines = await widget.repository.bankLines();
      return lines
          .where(
            (line) =>
                line.isApproved &&
                (line.transaction.referenceNo == widget.reference ||
                    line.transaction.transactionId == widget.reference),
          )
          .firstOrNull;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Bank statement line could not be read',
        tag: 'Ledger',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ReconciliationQueueItem?>(
    future: _line,
    builder: (context, snapshot) {
      final line = snapshot.data?.transaction;
      if (line == null) return const SizedBox.shrink();
      return testId(
        'finance_receipt_bank_line',
        SelectableText(
          [
            'Ekstre satırı: ${DateFormat('dd.MM.yyyy').format(line.date)} · ${formatTry(line.amount)}',
            if (line.senderName case final sender?) 'Gönderen: $sender',
            if (line.senderIban case final iban?) iban,
            line.description,
          ].join('\n'),
          key: const Key('finance_receipt_bank_line'),
        ),
      );
    },
  );
}
