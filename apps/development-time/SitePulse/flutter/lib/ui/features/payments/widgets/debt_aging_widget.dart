part of '../views/payment_tracking_page.dart';

class DebtAgingWidget extends StatelessWidget {
  final DashboardController controller;
  final bool isEmbedded;

  const DebtAgingWidget({
    super.key,
    required this.controller,
    this.isEmbedded = false,
  });

  @override
  Widget build(BuildContext context) {
    if (controller.isDebtAgingLoading) {
      return testId('debt_aging_loading', const SpSkeletonList());
    }
    if (controller.debtAgingError != null) {
      return testId(
        'debt_aging_error',
        SpErrorState(
          error: controller.debtAgingError,
          title: 'Borç yaşlandırma raporu yüklenemedi',
          message: 'Borç bilgileri alınamadı. Site verileriniz değişmedi.',
          onRetry: () => controller.fetchDebtAgingReport(),
        ),
      );
    }
    final report = controller.debtAgingReport;

    if (report == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        controller.fetchDebtAgingReport();
      });
      return const SpSkeletonList();
    }

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 2.2,
          children: [
            testId(
              'aging_bucket_current',
              _buildAgingSummaryTile(
                context,
                'Vadesi Gelmemiş',
                formatTry(report.totalCurrent),
                Colors.blue,
                'Normal döngü',
              ),
            ),
            testId(
              'aging_bucket_1_30',
              _buildAgingSummaryTile(
                context,
                '1 - 30 Gün Gecikmiş',
                formatTry(report.total1to30Days),
                Colors.amber.shade700,
                'Hatırlatma SMS',
              ),
            ),
            testId(
              'aging_bucket_31_60',
              _buildAgingSummaryTile(
                context,
                '31 - 60 Gün Gecikmiş',
                formatTry(report.total31to60Days),
                Colors.orange.shade800,
                'İhtar mektubu',
              ),
            ),
            testId(
              'aging_bucket_60_plus',
              _buildAgingSummaryTile(
                context,
                '60+ Gün (Yasal Takip)',
                formatTry(report.total60PlusDays),
                Colors.red.shade700,
                'Hukuki takip adayı',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'KMK %5 Gecikme Zammı',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    testId(
                      'aging_total_penalty',
                      Text(
                        '+${formatTry(report.totalPenalty)}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppColors.dangerText(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(height: 30, width: 1, color: AppColors.border(context)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Toplam Açık Alacak',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    testId(
                      'aging_grand_total',
                      Text(
                        formatTry(report.grandTotal),
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryText(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: const Text(
                'Daire Bazlı Borç Yaşlandırma',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${report.brackets.length} Daire Borçlu',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary(context),
                  ),
                ),
                if (report.brackets.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  testId(
                    'btn_remind_batch',
                    TextButton.icon(
                      onPressed: () =>
                          _sendBatchPaymentReminder(context, report),
                      icon: const Icon(Icons.send_outlined, size: 14),
                      label: const Text(
                        'Toplu Hatırlat',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (report.brackets.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.inbox_outlined,
                    size: 48,
                    color: AppColors.textSecondary(context)
                        .withValues(alpha: 0.5),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Sitede vadesi geçmiş veya açık borç bulunmuyor. Tebrikler!',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary(context)),
                  ),
                ],
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: report.brackets.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final b = report.brackets[index];
              return _buildDebtAgingBracketCard(context, b);
            },
          ),
      ],
    );

    return isEmbedded ? column : SingleChildScrollView(child: column);
  }

  Future<void> _sendPaymentReminder(
    BuildContext context,
    DebtAgingBracketDto bracket,
  ) async {
    final confirmed = await showSpConfirmDialog(
      context,
      title: 'Ödeme Hatırlatması',
      message:
          '${bracket.unitLabel} sakinleri (${bracket.residentName}) için toplam ${formatTry(bracket.totalOutstanding)} tutarındaki açık borç hatırlatması gönderilsin mi?',
      confirmLabel: 'Hatırlat',
      confirmKey: 'btn_confirm_remind',
    );
    if (confirmed && context.mounted) {
      SpToast.success(
        context,
        '${bracket.unitLabel} için ödeme hatırlatması gönderildi.',
      );
    }
  }

  Future<void> _sendBatchPaymentReminder(
    BuildContext context,
    DebtAgingReportDto report,
  ) async {
    final confirmed = await showSpConfirmDialog(
      context,
      title: 'Toplu Ödeme Hatırlatması',
      message:
          'Vadesi geçmiş ${report.brackets.length} daire için ödeme hatırlatması gönderilsin mi?',
      confirmLabel: 'Tümüne Gönder',
      confirmKey: 'btn_confirm_remind_batch',
    );
    if (confirmed && context.mounted) {
      SpToast.success(
        context,
        'Tüm borçlu daireler için ödeme hatırlatmaları gönderildi.',
      );
    }
  }

  Widget _buildAgingSummaryTile(
    BuildContext context,
    String title,
    String amount,
    Color color,
    String subtitle,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary(context),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            amount,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDebtAgingBracketCard(
    BuildContext context,
    DebtAgingBracketDto bracket,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bracket.unitLabel,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${bracket.residentName} • ${bracket.debtorType == "TENANT" ? "Kiracı" : "Kat Maliki"}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatTry(bracket.totalOutstanding),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.dangerText(context),
                    ),
                  ),
                  if (bracket.accruedDelayPenalty > Decimal.zero)
                    Text(
                      '+${formatTry(bracket.accruedDelayPenalty)} Faiz',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.dangerText(context),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Wrap(
                  runSpacing: AppSpacing.xs,
                  children: [
                    if (bracket.currentDue > Decimal.zero)
                      _buildBracketPill(
                        'Cari: ${formatTry(bracket.currentDue)}',
                        SpTone.info,
                      ),
                    if (bracket.overdue1to30Days > Decimal.zero)
                      _buildBracketPill(
                        '1-30g: ${formatTry(bracket.overdue1to30Days)}',
                        SpTone.warning,
                      ),
                    if (bracket.overdue31to60Days > Decimal.zero)
                      _buildBracketPill(
                        '31-60g: ${formatTry(bracket.overdue31to60Days)}',
                        SpTone.warning,
                        icon: Icons.schedule,
                      ),
                    if (bracket.overdue60PlusDays > Decimal.zero)
                      _buildBracketPill(
                        '60+g: ${formatTry(bracket.overdue60PlusDays)}',
                        SpTone.danger,
                        icon: Icons.error_outline,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              testId(
                'btn_remind_${bracket.unitId}',
                OutlinedButton.icon(
                  onPressed: () => _sendPaymentReminder(context, bracket),
                  icon: const Icon(
                    Icons.notifications_active_outlined,
                    size: 14,
                  ),
                  label: const Text('Hatırlat', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Aging buckets map to tones; 31-60 and 60+ also carry an icon so the two
  /// overdue levels differ by more than colour.
  Widget _buildBracketPill(String text, SpTone tone, {IconData? icon}) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: SpStatusBadge(label: text, tone: tone, icon: icon),
    );
  }
}
