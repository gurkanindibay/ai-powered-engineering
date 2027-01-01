import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';

import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import '../components/tr_formats.dart';
import 'receipt_actions.dart';

/// The receipt lines of the account statement and its advance movements.
class StatementReceiptRow extends StatelessWidget {
  final StatementReceipt receipt;
  const StatementReceiptRow({super.key, required this.receipt});

  String get _months => receipt.periods.map(trMonthLabel).join(', ');

  String? get _payerLabel => switch (receipt.payerRole.toUpperCase()) {
    'OWNER' => AppStrings.payerRoleOwner,
    'TENANT' => AppStrings.payerRoleTenant,
    _ => null,
  };

  List<String> get _notes => [
    if (receipt.isReversal) 'İptal / iade makbuzu',
    if (receipt.isAdvanceOffset) 'Avanstan mahsup (yeni ödeme değil)',
    if (receipt.reversed) 'iptal edildi',
  ];

  String? get _day => receipt.issuedAt == null
      ? null
      : DateFormat('dd.MM.yyyy').format(receipt.issuedAt!.toLocal());

  @override
  Widget build(BuildContext context) {
    final months = _months.isEmpty
        ? (receipt.isAdvanceOffset ? 'Avanstan mahsup' : 'Avans yükleme')
        : _months;
    final subtitle = [
      receipt.receiptNumber,
      ?_day,
      if (_payerLabel != null) AppStrings.receiptPayerLabel(_payerLabel!),
      ..._notes,
    ].join(' · ');
    return testId(
      'statement_receipt_${receipt.receiptNumber}',
      ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        onTap: () => _open(context),
        leading: Icon(
          receipt.isReversal ? Icons.undo : Icons.receipt_long_outlined,
          color: AppColors.accentCyan,
        ),
        title: Text(
          '$months · ${formatTry(receipt.totalAmount)}',
          style: TextStyle(
            color: AppColors.textPrimary(context),
            fontSize: SpFontSize.body,
            decoration: receipt.reversed ? TextDecoration.lineThrough : null,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: SpFontSize.caption,
          ),
        ),
        trailing: testId(
          'statement_receipt_pdf_${receipt.receiptNumber}',
          IconButton(
            tooltip: 'PDF indir',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => downloadReceiptPdf(context, receipt.receiptNumber),
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context) {
    AppFullscreenPage.push<void>(
      context: context,
      builder: (ctx) => AppFullscreenPage(
        title: 'Makbuz',
        subtitle: receipt.receiptNumber,
        icon: const Icon(
          Icons.receipt_long_outlined,
          color: AppColors.accentCyan,
        ),
        child: testId(
          'statement_receipt_detail',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (label, value) in [
                ('Tutar', formatTry(receipt.totalAmount)),
                (
                  'Ödenen ay',
                  _months.isEmpty
                      ? (receipt.isAdvanceOffset
                            ? 'Avanstan mahsup'
                            : 'Avans yükleme')
                      : _months,
                ),
                ('Tarih', _day ?? '—'),
                if (_payerLabel != null) ('Ödeyen', _payerLabel!),
                if (_notes.isNotEmpty) ('Durum', _notes.join(' · ')),
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(label),
                  subtitle: Text(value),
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => downloadReceiptPdf(ctx, receipt.receiptNumber),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('Makbuz PDF indir'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

bool movesAdvance(StatementReceipt receipt) =>
    (receipt.advanceChange ?? Decimal.zero) != Decimal.zero;

/// Top-ups and offsets behind the advance balance shown above (#1751).
class StatementAdvanceMovements extends StatelessWidget {
  final List<StatementReceipt> receipts;
  final List<StatementAdvancePayout> payouts;
  final List<StatementAdvanceCredit> credits;
  const StatementAdvanceMovements({
    super.key,
    required this.receipts,
    this.payouts = const [],
    this.credits = const [],
  });

  @override
  Widget build(BuildContext context) => testId(
    'statement_advance_movements',
    Column(
      key: const Key('statement_advance_movements'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Avans hareketleri',
          style: TextStyle(
            color: AppColors.textPrimary(context),
            fontSize: SpFontSize.title,
            fontWeight: FontWeight.w700,
          ),
        ),
        for (final credit in credits)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Düzeltme alacağı'),
            subtitle: Text(
              [
                if (credit.creditedAt != null)
                  DateFormat('dd.MM.yyyy').format(credit.creditedAt!.toLocal()),
                credit.debtorType == 'TENANT' ? 'Kiracı' : 'Kat maliki',
                credit.reference,
              ].join(' · '),
            ),
            trailing: Text('+${formatTry(credit.amount)}'),
          ),
        for (final receipt in receipts.where(movesAdvance))
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              receipt.isReversal
                  ? 'İptal / iade'
                  : receipt.isAdvanceOffset
                  ? 'Avanstan mahsup'
                  : 'Avans yükleme · ${formatTry((receipt.advanceChange ?? Decimal.zero).abs())}',
            ),
            subtitle: Text(
              [
                if (receipt.issuedAt != null)
                  DateFormat('dd.MM.yyyy').format(receipt.issuedAt!.toLocal()),
                receipt.payerRole == 'TENANT' ? 'Kiracı' : 'Kat maliki',
                receipt.receiptNumber,
              ].join(' · '),
            ),
            trailing: Text(
              '${receipt.advanceChange! > Decimal.zero ? '+' : '-'}'
              '${formatTry(receipt.advanceChange!.abs())}',
            ),
          ),
        for (final payout in payouts)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Avans iadesi'),
            subtitle: Text(
              [
                if (payout.paidAt != null)
                  DateFormat('dd.MM.yyyy').format(payout.paidAt!.toLocal()),
                payout.debtorType == 'TENANT' ? 'Kiracı' : 'Kat maliki',
                ?payout.paymentReference,
              ].join(' · '),
            ),
            trailing: Text('-${formatTry(payout.amount)}'),
          ),
      ],
    ),
  );
}
