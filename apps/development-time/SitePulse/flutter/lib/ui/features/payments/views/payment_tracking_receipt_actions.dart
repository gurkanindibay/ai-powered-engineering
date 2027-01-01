part of 'payment_tracking_page.dart';

class PaymentTrackingReceiptActions {
  static String _roleLabel(DebtorType role) =>
      role == DebtorType.tenant ? 'Kiracı' : 'Kat Maliki';

  static Future<void> openReceiptViewer(
    BuildContext context, {
    required DashboardController controller,
    required String identifier,
    PaymentReceiptDto? confirmedReceipt,
  }) async {
    final receipt =
        confirmedReceipt ?? await controller.fetchReceipt(identifier);
    if (!context.mounted || receipt == null) return;

    final byPeriod = <String, Decimal>{};
    for (final line in receipt.allocationBreakdown) {
      if (line.period.isEmpty || line.dueId == null) continue;
      byPeriod.update(
        line.period,
        (total) => total + line.principalPaid + line.penaltyPaid,
        ifAbsent: () => line.principalPaid + line.penaltyPaid,
      );
    }

    await AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => AppFullscreenPage(
        title: 'Dijital Tahsilat Makbuzu',
        subtitle:
            '#${receipt.receiptNumber} • ${formatDisplayDate(receipt.issuedAt.toLocal())}',
        bottomBar: AppFullscreenPage.buildBottomBar(
          context: ctx,
          children: [
            testId(
              'btn_share_receipt',
              OutlinedButton.icon(
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Paylaş / PDF'),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => downloadReceiptPdf(
                  ctx,
                  receipt.receiptNumber,
                  siteId: receipt.siteId,
                ),
              ),
            ),
            // Site staff may reverse a collection or virman receipt (SPEC-006 O-2, SPEC-007 R1).
            if (controller.userRole == UserRole.siteManager &&
                receipt.receiptNumber.startsWith('TAH-') &&
                !receipt.cancelled)
              testId(
                'btn_reverse_receipt',
                OutlinedButton.icon(
                  icon: const Icon(Icons.undo),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('İptal / iade'),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    foregroundColor: AppColors.dangerText(ctx),
                  ),
                  onPressed: () async {
                    final reversal = await reverseReceiptWithReason(
                      ctx,
                      receipt.receiptNumber,
                      siteId: receipt.siteId,
                    );
                    if (reversal != null && ctx.mounted) {
                      await controller.paymentsController
                          .refreshAfterLedgerChange(receipt.siteId);
                      if (ctx.mounted) Navigator.pop(ctx);
                    }
                  },
                ),
              ),
            ElevatedButton.icon(
              icon: const Icon(Icons.check),
              label: const Text(AppStrings.close),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                backgroundColor: AppColors.primaryFill,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (receipt.reassignmentStatus case final status?)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SpStatusBadge(
                      label: status == 'PENDING'
                          ? 'Aktarım onay bekliyor'
                          : 'Aktarım onaylandı',
                      tone: status == 'PENDING'
                          ? SpTone.warning
                          : SpTone.success,
                    ),
                  ),
                ),
              if (controller.userRole == UserRole.siteManager &&
                  receipt.receiptNumber.startsWith('TAH-') &&
                  !receipt.cancelled &&
                  receipt.reassignmentStatus == null)
                testId('btn_request_payment_reassignment', OutlinedButton.icon(
                  key: const Key('btn_request_payment_reassignment'),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Ödeme aktarımı iste'),
                  onPressed: () async {
                    final sent = await PaymentReassignmentRequestPage.open(ctx, receipt);
                    if (sent == true && ctx.mounted) {
                      SpToast.success(ctx, 'Aktarım talebi onaya gönderildi.');
                    }
                  },
                )),
              if (receipt.cancelled)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: testId(
                    'receipt_cancelled_banner',
                    const SpGuidanceCard(
                      key: Key('receipt_cancelled_banner'),
                      icon: Icons.block,
                      title: 'İptal edildi',
                      message:
                          'Bu makbuz iptal edildi; tahsilat geçerli değildir.',
                      tone: SpTone.danger,
                      tonedBorder: true,
                    ),
                  ),
                ),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surface(ctx),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.3),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                controller.siteName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                'Site Yönetimi Tahsilat Makbuzu',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary(ctx),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: testId(
                            'receipt_number',
                            Text(
                              receipt.receiptNumber,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppColors.primaryText(context),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          Text(
                            receipt.paymentChannel == 'INTER_LEDGER'
                                ? 'AVANSTAN MAHSUP EDİLEN TUTAR'
                                : 'TOPLAM TAHSİLAT TUTARI',
                            style: const TextStyle(
                              fontSize: 12,
                              letterSpacing: 1.1,
                            ),
                          ),
                          const SizedBox(height: 4),
                          testId(
                            'receipt_total',
                            Text(
                              formatTry(receipt.totalAmount),
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                color: AppColors.successText(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    PaymentTrackingReceiptActions._buildReceiptRowStatic(
                      ctx,
                      'Daire:',
                      receipt.unitLabel ?? '-',
                    ),
                    PaymentTrackingReceiptActions._buildReceiptRowStatic(
                      ctx,
                      'Ödeyen:',
                      switch (receipt.payerRelation) {
                        final relation? =>
                          '${receipt.payerName} (${_roleLabel(relation)})',
                        null => receipt.payerName,
                      },
                    ),
                    if (receipt.onBehalfOfName != null)
                      testId(
                        'receipt_on_behalf',
                        PaymentTrackingReceiptActions._buildReceiptRowStatic(
                          ctx,
                          'Adına Ödenen:',
                          '${receipt.onBehalfOfName} (${_roleLabel(receipt.onBehalfOfType ?? DebtorType.owner)})',
                        ),
                      ),
                    PaymentTrackingReceiptActions._buildReceiptRowStatic(
                      ctx,
                      'Ödeme Kanalı:',
                      PaymentTrackingPage.channelLabel(receipt.paymentChannel),
                    ),
                    PaymentTrackingReceiptActions._buildReceiptRowStatic(
                      ctx,
                      'Tahsilat Tarihi:',
                      formatDisplayDate(receipt.issuedAt.toLocal()),
                    ),
                    if (receipt.valueDate case final valueDate?)
                      testId(
                        'receipt_value_date',
                        PaymentTrackingReceiptActions._buildReceiptRowStatic(
                          ctx,
                          'Valör Tarihi:',
                          formatDisplayDate(valueDate),
                        ),
                      ),
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 12),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Mahsup ve Tahsisat Detayı',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    testId(
                      'receipt_allocated_principal',
                      PaymentTrackingReceiptActions._buildReceiptRowStatic(
                        ctx,
                        'Ana Para Borcu:',
                        formatTry(receipt.allocatedPrincipal),
                      ),
                    ),
                    testId(
                      'receipt_allocated_penalty',
                      PaymentTrackingReceiptActions._buildReceiptRowStatic(
                        ctx,
                        'Yasal gecikme tazminatı (aylık %5):',
                        formatTry(receipt.allocatedPenalty),
                      ),
                    ),
                    for (final notice in byPeriod.keys
                        .map(
                          (period) => closedMonthNotice(
                            controller.duesPeriods,
                            trMonthLabel(period),
                            receipt.issuedAt.toLocal(),
                          ),
                        )
                        .nonNulls)
                      testId(
                        'receipt_closed_month',
                        Text(
                          notice,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.warningText(ctx),
                          ),
                        ),
                      ),
                    for (final period in byPeriod.entries)
                      _buildReceiptRowStatic(
                        ctx,
                        period.key,
                        formatTry(period.value),
                      ),
                    if (receipt.allocatedAdvance > Decimal.zero)
                      testId(
                        'receipt_allocated_advance',
                        PaymentTrackingReceiptActions._buildReceiptRowStatic(
                          ctx,
                          'Avans Bakiyesine Aktarılan:',
                          formatTry(receipt.allocatedAdvance),
                        ),
                      ),
                    if (receipt.isRentOffsetEligible) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.purple.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.purple.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.gavel,
                                  color: Colors.purple,
                                  size: 16,
                                ),
                                SizedBox(width: 6),
                                Text(
                                  'KİRA MAHSUBU UYGUNLUK BİLDİRİMİ',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: Colors.purple,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            testId(
                              'receipt_rent_offset_note',
                              Text(
                                receipt.legalStatutoryNote ?? '634 sayılı KMK Madde 20 & 22 uyarınca ortak demirbaş giderleri Kat Maliki sorumluluğundadır. Kiracı tarafından ödenen bu tutar TBK Madde 314 gereği kira bedelinden mahsup edilebilir.',
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.background(ctx),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.verified,
                                color: AppColors.primary,
                                size: 14,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'SHA-256 Dijital Doğrulama Kodu',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          SelectableText(
                            receipt.verificationHash,
                            style: const TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _buildReceiptRowStatic(
    BuildContext context,
    String label,
    String value,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
          Flexible(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
