import 'package:flutter/material.dart';
import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import '../../dashboard/dashboard_controller.dart';
import '../../payments/receipt_actions.dart';

class ResidentReceiptDetailPage extends StatefulWidget {
  const ResidentReceiptDetailPage({
    required this.controller,
    required this.transaction,
    super.key,
  });

  final DashboardController controller;
  final AccountTransactionItem transaction;

  @override
  State<ResidentReceiptDetailPage> createState() =>
      _ResidentReceiptDetailPageState();
}

class _ResidentReceiptDetailPageState extends State<ResidentReceiptDetailPage> {
  Future<PaymentReceiptDto?>? _receiptFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tx = widget.transaction;
      final future = widget.controller.fetchReceipt(
        tx.receiptNumber ?? tx.id,
        siteId: widget.controller.activeUnit.siteId,
      );
      setState(() {
        _receiptFuture = future;
      });
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PaymentReceiptDto?>(
    future: _receiptFuture,
    builder: (context, snapshot) {
      final receipt = snapshot.data;
      return AppFullscreenPage(
        title: 'Ödeme Dekontu Detayı',
        subtitle: receipt == null
            ? 'Resmi Dijital Tahsilat Belgesi'
            : 'Resmi Dijital Tahsilat Belgesi • ${receipt.receiptNumber}',
        icon: const Icon(Icons.verified, color: AppColors.accentGreen),
        bottomBar: AppFullscreenPage.buildBottomBar(
          context: context,
          children: [
            if (receipt != null)
              testId(
                'home_receipt_download',
                OutlinedButton.icon(
                  onPressed: () => downloadReceiptPdf(
                    context,
                    receipt.receiptNumber,
                    siteId: receipt.siteId,
                  ),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('PDF İndir'),
                ),
              ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryFill,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Kapat'),
            ),
          ],
        ),
        child: _buildContent(context, snapshot, receipt),
      );
    },
  );

  Widget _buildContent(
    BuildContext context,
    AsyncSnapshot<PaymentReceiptDto?> snapshot,
    PaymentReceiptDto? receipt,
  ) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (receipt == null) {
      return const Center(
        child: Text('Resmi makbuz bilgileri şu anda alınamıyor.'),
      );
    }

    final tx = widget.transaction;
    final controller = widget.controller;
    final unit = controller.activeUnit;
    final siteName = unit.siteName.isNotEmpty
        ? unit.siteName
        : controller.siteName;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'TAHSİLAT MAKBUZU',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
              ),
              const Text('ONAYLANDI'),
            ],
          ),
          const SizedBox(height: 14),
          Center(
            child: Column(
              children: [
                testId(
                  'home_receipt_amount',
                  Text(
                    formatTry(receipt.totalAmount),
                    style: TextStyle(
                      color: AppColors.successText(context),
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tx.title,
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Divider(color: AppColors.border(context)),
          const SizedBox(height: 12),
          testId(
            'home_receipt_number',
            _receiptRow(context, 'İşlem / Makbuz No:', receipt.receiptNumber),
          ),
          const SizedBox(height: 8),
          _receiptRow(context, 'İşlem Tarihi:', tx.date),
          const SizedBox(height: 8),
          _receiptRow(
            context,
            'Site & Daire:',
            '$siteName • ${unit.block} Blok D:${unit.unitNo}',
          ),
          const SizedBox(height: 8),
          _receiptRow(context, 'Ödeyen:', receipt.payerName),
          const SizedBox(height: 8),
          _receiptRow(context, 'Açıklama:', tx.subtitle),
          if (receipt.issuerTaxId?.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            testId(
              'home_receipt_tax_id',
              _receiptRow(context, 'Site Vergi No:', receipt.issuerTaxId!),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            'Aidat Tahsisatı',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 8),
          if (receipt.allocationBreakdown.isEmpty)
            _receiptRow(
              context,
              'Borçlara mahsup',
              formatTry(receipt.allocatedPrincipal + receipt.allocatedPenalty),
            )
          else
            ...receipt.allocationBreakdown.asMap().entries.map((entry) {
              final item = entry.value;
              return testId(
                'home_receipt_allocation_${entry.key}',
                _receiptRow(
                  context,
                  '${item.period} • ${_expenseTypeLabel(item.expenseType)}',
                  formatTry(item.principalPaid + item.penaltyPaid),
                ),
              );
            }),
          if (receipt.allocatedAdvance > Decimal.zero)
            _receiptRow(
              context,
              'Avans bakiyesine aktarılan',
              formatTry(receipt.allocatedAdvance),
            ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.background(context),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: const Text(
              'Bu makbuz SitePulse elektronik aidat yönetim sistemi tarafından doğrulanmıştır.',
            ),
          ),
        ],
      ),
    );
  }
}

String _expenseTypeLabel(String type) => switch (type) {
  'CAPITAL_DUES' => 'Demirbaş aidatı',
  'OPERATIONAL_DUES' => 'İşletme aidatı',
  _ => 'Aidat',
};

Widget _receiptRow(BuildContext context, String label, String value) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  mainAxisAlignment: MainAxisAlignment.spaceBetween,
  children: [
    Flexible(
      child: Text(
        label,
        style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
      ),
    ),
    const SizedBox(width: 8),
    Expanded(
      child: Text(
        value,
        textAlign: TextAlign.end,
        style: TextStyle(
          color: AppColors.textPrimary(context),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  ],
);
