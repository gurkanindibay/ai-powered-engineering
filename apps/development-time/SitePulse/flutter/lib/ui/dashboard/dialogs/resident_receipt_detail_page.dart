import 'package:flutter/material.dart';
import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import '../../payments/receipt_actions.dart';

class ResidentReceiptDetailPage extends StatefulWidget {
  const ResidentReceiptDetailPage({
    required this.loadReceipt,
    required this.transactionTitle,
    required this.transactionAmount,
    required this.transactionDate,
    required this.transactionSubtitle,
    required this.siteAndUnitLabel,
    super.key,
  });

  final Future<PaymentReceiptDto?> Function() loadReceipt;
  final String transactionTitle;
  final Decimal transactionAmount;
  final String transactionDate;
  final String transactionSubtitle;
  final String siteAndUnitLabel;

  @override
  State<ResidentReceiptDetailPage> createState() =>
      _ResidentReceiptDetailPageState();
}

class _ResidentReceiptDetailPageState extends State<ResidentReceiptDetailPage> {
  Future<PaymentReceiptDto?>? _receiptFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _load() {
    if (!mounted) return;
    final future = widget.loadReceipt();
    setState(() {
      _receiptFuture = future;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PaymentReceiptDto?>(
    future: _receiptFuture,
    builder: (context, snapshot) {
      final receipt = snapshot.data;
      return AppFullscreenPage(
        title: AppStrings.receiptPageTitle,
        subtitleMaxLines: 2,
        subtitle: receipt == null
            ? AppStrings.receiptPageSubtitle
            : '${AppStrings.receiptPageSubtitle} • ${receipt.receiptNumber}',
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
                  label: const Text(AppStrings.receiptDownloadPdf),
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
              child: const Text(AppStrings.close),
            ),
          ],
        ),
        child: _buildContent(context, snapshot, receipt),
      );
    },
  );

  /// Shown when the official receipt cannot be loaded: keeps the transaction
  /// summary the resident already has and offers a retry.
  Widget _buildUnavailable(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.border(context)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        testId(
          'home_receipt_unavailable',
          const Text(AppStrings.receiptUnavailable),
        ),
        const SizedBox(height: 14),
        _receiptRow(
          context,
          AppStrings.receiptRowAmount,
          formatTry(widget.transactionAmount),
        ),
        const SizedBox(height: 8),
        _receiptRow(
          context,
          AppStrings.receiptRowTransaction,
          widget.transactionTitle,
        ),
        const SizedBox(height: 8),
        _receiptRow(context, AppStrings.receiptRowDate, widget.transactionDate),
        const SizedBox(height: 8),
        _receiptRow(
          context,
          AppStrings.receiptRowSiteUnit,
          widget.siteAndUnitLabel,
        ),
        const SizedBox(height: 8),
        _receiptRow(
          context,
          AppStrings.receiptRowDescription,
          widget.transactionSubtitle,
        ),
        const SizedBox(height: 14),
        testId(
          'home_receipt_retry',
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: const Text(AppStrings.retry),
          ),
        ),
      ],
    ),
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
      return _buildUnavailable(context);
    }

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
                  receipt.paymentChannel == 'INTER_LEDGER'
                      ? AppStrings.advanceOffsetHeading
                      : AppStrings.receiptHeading,
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.accentGreen.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  AppStrings.receiptApproved,
                  style: TextStyle(
                    color: AppColors.successText(context),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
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
                  widget.transactionTitle,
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
            _receiptRow(
              context,
              AppStrings.receiptRowNumber,
              receipt.receiptNumber,
            ),
          ),
          const SizedBox(height: 8),
          _receiptRow(
            context,
            AppStrings.receiptRowDate,
            widget.transactionDate,
          ),
          const SizedBox(height: 8),
          _receiptRow(
            context,
            AppStrings.receiptRowSiteUnit,
            widget.siteAndUnitLabel,
          ),
          const SizedBox(height: 8),
          _receiptRow(
            context,
            receipt.paymentChannel == 'INTER_LEDGER'
                ? AppStrings.receiptRowAdvanceOwner
                : AppStrings.receiptRowPayer,
            receipt.payerName,
          ),
          if (receipt.paymentChannel == 'INTER_LEDGER') ...[
            const SizedBox(height: 8),
            testId(
              'home_receipt_advance_note',
              const Text(AppStrings.advanceOffsetNote),
            ),
          ],
          const SizedBox(height: 8),
          _receiptRow(
            context,
            AppStrings.receiptRowDescription,
            widget.transactionSubtitle,
          ),
          if (receipt.issuerTaxId?.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            testId(
              'home_receipt_tax_id',
              _receiptRow(
                context,
                AppStrings.receiptRowTaxId,
                receipt.issuerTaxId!,
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            AppStrings.receiptAllocationHeading,
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 8),
          if (receipt.allocationBreakdown.isEmpty)
            _receiptRow(
              context,
              AppStrings.receiptAllocatedToDebts,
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
              AppStrings.receiptAllocatedToAdvance,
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
            child: Row(
              children: [
                const Icon(
                  Icons.security,
                  size: 16,
                  color: AppColors.accentGreen,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    AppStrings.receiptVerificationFooter,
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _expenseTypeLabel(String type) => switch (type) {
  'CAPITAL_DUES' => AppStrings.receiptExpenseCapital,
  'OPERATIONAL_DUES' => AppStrings.receiptExpenseOperational,
  _ => AppStrings.receiptExpenseDefault,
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
