part of '../views/payment_tracking_page.dart';

class DebtAgingWidget extends StatefulWidget {
  final DashboardController controller;
  final bool isEmbedded;

  /// Reminder transport; defaults to the same collections reminder endpoint the
  /// collections workspace uses.
  final PaymentsPhase3Repository? repository;

  /// Called after reminders went out (or had already gone out today), so views
  /// showing the last reminder date can reload.
  final VoidCallback? onRemindersSent;

  const DebtAgingWidget({
    super.key,
    required this.controller,
    this.isEmbedded = false,
    this.repository,
    this.onRemindersSent,
  });

  @override
  State<DebtAgingWidget> createState() => _DebtAgingWidgetState();
}

class _DebtAgingWidgetState extends State<DebtAgingWidget> {
  /// True while the batch reminder loop runs; blocks a second batch send.
  bool _batchSending = false;

  DashboardController get controller => widget.controller;
  bool get isEmbedded => widget.isEmbedded;

  PaymentsPhase3Repository get _repo =>
      widget.repository ?? RepositoryRegistry.paymentsPhase3();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => _buildContent(context),
  );

  Widget _buildContent(BuildContext context) {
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

    final principalTotal =
        report.totalCurrent +
        report.total1to30Days +
        report.total31to60Days +
        report.total60PlusDays;

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        testId(
          'aging_scope_header',
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Borç Yaşlandırma (Tüm dönemler)',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Tüm dönemlere ait açık aidat anaparası; gecikme zammı altta ayrıca toplanır.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              const SpStatusBadge(
                label: 'Tüm dönemler • Anapara',
                tone: SpTone.info,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final tiles = [
              testId(
                'aging_bucket_current',
                _buildAgingSummaryTile(
                  context,
                  'Vadesi Gelmemiş',
                  formatTry(report.totalCurrent),
                  Colors.blue,
                  'Normal döngü • Anapara',
                ),
              ),
              testId(
                'aging_bucket_1_30',
                _buildAgingSummaryTile(
                  context,
                  '1 - 30 Gün Gecikmiş',
                  formatTry(report.total1to30Days),
                  Colors.amber.shade700,
                  'E-posta hatırlatması • Anapara',
                ),
              ),
              testId(
                'aging_bucket_31_60',
                _buildAgingSummaryTile(
                  context,
                  '31 - 60 Gün Gecikmiş',
                  formatTry(report.total31to60Days),
                  Colors.orange.shade800,
                  'İhtar mektubu • Anapara',
                ),
              ),
              testId(
                'aging_bucket_60_plus',
                _buildAgingSummaryTile(
                  context,
                  '60+ Gün (Yasal Takip)',
                  formatTry(report.total60PlusDays),
                  Colors.red.shade700,
                  'Hukuki takip adayı • Anapara',
                ),
              ),
            ];

            if (constraints.maxWidth >= 720) {
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < tiles.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(child: tiles[i]),
                    ],
                  ],
                ),
              );
            }

            if (constraints.maxWidth >= 340) {
              return Column(
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: tiles[0]),
                        const SizedBox(width: 10),
                        Expanded(child: tiles[1]),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: tiles[2]),
                        const SizedBox(width: 10),
                        Expanded(child: tiles[3]),
                      ],
                    ),
                  ),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  tiles[i],
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final principalItem = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Anapara (4 Kutu Toplamı)',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  testId(
                    'aging_total_principal',
                    Text(
                      formatTry(principalTotal),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary(context),
                      ),
                    ),
                  ),
                ],
              );
              final penaltyItem = Column(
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
              );
              final grandTotalItem = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Toplam Açık Alacak (Anapara + Zam)',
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
              );

              if (constraints.maxWidth >= 520) {
                return Row(
                  children: [
                    Expanded(child: principalItem),
                    const SizedBox(width: 14),
                    Container(
                      height: 30,
                      width: 1,
                      color: AppColors.border(context),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: penaltyItem),
                    const SizedBox(width: 14),
                    Container(
                      height: 30,
                      width: 1,
                      color: AppColors.border(context),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: grandTotalItem),
                  ],
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  principalItem,
                  const Divider(height: 16),
                  penaltyItem,
                  const Divider(height: 16),
                  grandTotalItem,
                ],
              );
            },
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
                      key: const Key('btn_remind_batch'),
                      onPressed: _batchSending
                          ? null
                          : () => _sendBatchPaymentReminder(context, report),
                      icon: _batchSending
                          ? testId(
                              'remind_batch_progress',
                              const SizedBox(
                                key: Key('remind_batch_progress'),
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : const Icon(Icons.send_outlined, size: 14),
                      label: Text(
                        _batchSending ? 'Gönderiliyor...' : 'Toplu Hatırlat',
                        style: const TextStyle(fontSize: 12),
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
      title: AppStrings.singleReminderTitle,
      message:
          '${bracket.unitLabel} sakinleri (${bracket.residentName}) için toplam ${formatTry(bracket.totalOutstanding)} tutarındaki açık borç hatırlatması ${AppStrings.reminderChannelEmail} ile gönderilsin mi?',
      confirmLabel: AppStrings.reminderActionLabel,
      confirmKey: 'btn_confirm_remind',
    );
    if (!confirmed || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final status = await _repo.sendCollectionReminder(
        bracket.unitId,
        debtorType: bracket.debtorType,
      );
      final (message, kind) = switch (status) {
        'SENT' => (
          '${bracket.unitLabel} için ödeme hatırlatması gönderildi.',
          ToastKind.success,
        ),
        'PARTIAL' => (ReminderStrings.partial, ToastKind.warning),
        'ALREADY_SENT' => (
          '${bracket.unitLabel}: ${AppStrings.reminderAlreadySentToday}',
          ToastKind.info,
        ),
        _ => (
          '${bracket.unitLabel} için hatırlatma gönderilemedi ($status). '
              'Sakinin iletişim izni olmayabilir.',
          ToastKind.warning,
        ),
      };
      SpToast.showOn(messenger, message, kind);
      if (mounted && (status == 'SENT' || status == 'ALREADY_SENT' || status == 'PARTIAL')) {
        widget.onRemindersSent?.call();
      }
    } catch (error) {
      SpToast.showOn(
        messenger,
        AppStrings.userErrorMessage(error),
        ToastKind.error,
      );
    }
  }

  Future<void> _sendBatchPaymentReminder(
    BuildContext context,
    DebtAgingReportDto report,
  ) async {
    final balances = await loadUnitBalances(_repo);
    if (!context.mounted) return;
    final confirmed = await showBatchReminderConfirmDialog(
      context,
      brackets: report.brackets,
      remindedToday: (b) =>
          balances?.remindedToday(b.unitId, b.debtorType) ?? false,
    );
    if (!confirmed || !context.mounted || _batchSending) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _batchSending = true);
    var sent = 0;
    var alreadySent = 0;
    var partial = 0;
    var notSent = 0;
    var failed = 0;
    Object? firstError;
    try {
      for (final bracket in report.brackets) {
        try {
          final status = await _repo.sendCollectionReminder(
            bracket.unitId,
            debtorType: bracket.debtorType,
          );
          if (status == 'SENT') {
            sent++;
          } else if (status == 'PARTIAL') {
            partial++;
          } else if (status == 'ALREADY_SENT') {
            alreadySent++;
          } else {
            notSent++;
          }
        } catch (error) {
          failed++;
          firstError ??= error;
        }
      }
    } finally {
      if (mounted) setState(() => _batchSending = false);
    }
    if (mounted && sent + alreadySent + partial > 0) widget.onRemindersSent?.call();
    if (failed == report.brackets.length && firstError != null) {
      SpToast.showOn(
        messenger,
        AppStrings.userErrorMessage(firstError),
        ToastKind.error,
      );
      return;
    }
    final problems = notSent + failed + partial;
    final summary = [
      if (sent > 0 || alreadySent == 0) '$sent hatırlatma gönderildi',
      if (alreadySent > 0) '$alreadySent daireye bugün zaten gönderilmişti',
      if (partial > 0) '$partial daireye kısmen gönderildi',
      if (notSent + failed > 0) '${notSent + failed} daire için gönderilemedi',
    ].join(', ');
    SpToast.showOn(
      messenger,
      problems == 0 && alreadySent == 0
          ? 'Tüm borçlu daireler için ödeme hatırlatmaları gönderildi ($sent).'
          : '$summary.',
      problems > 0
          ? ToastKind.warning
          : alreadySent > 0
          ? ToastKind.info
          : ToastKind.success,
    );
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
                      'Gecikme zammı dahil: ${formatTry(bracket.accruedDelayPenalty)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.dangerText(context),
                      ),
                    )
                  else
                    Text(
                      'Anapara (gecikme zammı yok)',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context),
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
                  key: Key('btn_remind_${bracket.unitId}'),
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
