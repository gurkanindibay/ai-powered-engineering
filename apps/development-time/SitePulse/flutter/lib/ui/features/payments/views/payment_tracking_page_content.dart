part of 'payment_tracking_page.dart';

class PaymentTrackingPage extends StatefulWidget {
  final DashboardController controller;
  final String? initialUnitId;
  final int initialTabIndex;

  const PaymentTrackingPage({
    super.key,
    required this.controller,
    this.initialUnitId,
    this.initialTabIndex = 0,
  });

  static Future<void> open(
    BuildContext context, {
    required DashboardController controller,
    String? initialUnitId,
    int initialTabIndex = 0,
  }) {
    return AppFullscreenPage.push(
      context: context,
      builder: (ctx) => PaymentTrackingPage(
        controller: controller,
        initialUnitId: initialUnitId,
        initialTabIndex: initialTabIndex,
      ),
    );
  }

  static String channelLabel(String code) {
    switch (code) {
      case 'VIRTUAL_IBAN':
        return 'Sanal IBAN';
      case 'BANK_STATEMENT':
        return 'Banka Ekstresi';
      case 'CREDIT_CARD':
        return 'Kredi Kartı';
      case 'MANUAL_CASH':
        return 'Elden Nakit';
      case 'INTER_LEDGER':
        return 'Virman / Avans';
      default:
        return 'Tüm Kanallar';
    }
  }

  static IconData channelIcon(String code) {
    switch (code) {
      case 'VIRTUAL_IBAN':
        return Icons.qr_code;
      case 'BANK_STATEMENT':
        return Icons.account_balance;
      case 'CREDIT_CARD':
        return Icons.credit_card;
      case 'MANUAL_CASH':
        return Icons.money;
      case 'INTER_LEDGER':
        return Icons.swap_horiz;
      default:
        return Icons.payment;
    }
  }

  static Color channelColor(String code) {
    switch (code) {
      case 'VIRTUAL_IBAN':
        return Colors.blue;
      case 'BANK_STATEMENT':
        return Colors.indigo;
      case 'CREDIT_CARD':
        return Colors.purple;
      case 'MANUAL_CASH':
        return AppColors.accentGreen;
      case 'INTER_LEDGER':
        return Colors.orange;
      default:
        return AppColors.primary;
    }
  }

  static String roleLabel(String code) {
    switch (code) {
      case 'TENANT':
        return 'Kiracı';
      case 'OWNER':
        return 'Kat Maliki';
      default:
        return 'Tüm Roller';
    }
  }

  static String settlementLabel(String code) {
    switch (code) {
      case 'SETTLED':
        return 'Eşleşti (Settled)';
      case 'UNMATCHED':
        return 'Havuzda Bekleyen';
      default:
        return 'Tüm Durumlar';
    }
  }

  @override
  State<PaymentTrackingPage> createState() => _PaymentTrackingPageState();
}

class _PaymentTrackingPageState extends State<PaymentTrackingPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadData();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    await widget.controller.fetchPaymentStream(unitId: widget.initialUnitId);
    await widget.controller.fetchDebtAgingReport();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        return AppFullscreenPage(
          title: 'Tahsilat & Ödeme Takibi',
          subtitle:
              '${widget.controller.siteName} • Çok Kanallı Kasa & Yaşlandırma',
          isScrollable: false,
          maxWidth: 960,
          actions: [
            testId(
              'action_advance_exit_settlement_queue',
              IconButton(
                key: const Key('action_advance_exit_settlement_queue'),
                icon: const Icon(Icons.assignment_turned_in_outlined),
                tooltip: 'Çıkış avans talepleri',
                onPressed: () => AdvanceExitSettlementQueuePage.open(context),
              ),
            ),
            testId(
              'action_seller_pays_override_queue',
              IconButton(
                key: const Key('action_seller_pays_override_queue'),
                icon: const Icon(Icons.swap_horiz),
                tooltip: 'Satıcı öder talepleri',
                onPressed: () => SellerPaysOverrideQueuePage.open(context),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Yenile',
              onPressed: _loadData,
            ),
            testId(
              'action_open_bank_reconciliation',
              IconButton(
                key: const Key('action_open_bank_reconciliation'),
                icon: const Icon(Icons.receipt_long),
                tooltip: 'Banka Ekstresi & Eşleştirme (Excel/MT940)',
                onPressed: () async {
                  await BankStatementReconciliationPage.open(
                    context,
                    controller: widget.controller,
                  );
                  _loadData();
                },
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add_card),
              tooltip: 'Manuel Tahsilat Girişi',
              onPressed: () => PaymentTrackingActions.openRecordManualPayment(
                context,
                controller: widget.controller,
                initialUnitId: widget.initialUnitId,
                onSaved: _loadData,
              ),
            ),
          ],
          bottomBar: AppFullscreenPage.buildBottomBar(
            context: context,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Avansı Demirbaşa Aktar (Virman)'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => PaymentTrackingActions.openInterLedgerTransfer(
                  context,
                  controller: widget.controller,
                  onCompleted: _loadData,
                ),
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.payments_outlined),
                label: const Text('Nakit/Banka Girişi'),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  backgroundColor: AppColors.primaryFill,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => PaymentTrackingActions.openRecordManualPayment(
                  context,
                  controller: widget.controller,
                  initialUnitId: widget.initialUnitId,
                  onSaved: _loadData,
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildKpiSummaryHeader(),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border(context)),
                ),
                child: TabBar(
                  controller: _tabController,
                  labelColor: AppColors.primary,
                  unselectedLabelColor: AppColors.textSecondary(context),
                  indicatorColor: AppColors.primary,
                  indicatorSize: TabBarIndicatorSize.tab,
                  tabs: const [
                    Tab(
                      key: Key('tab_payment_stream'),
                      icon: Icon(Icons.stream, size: 20),
                      text: 'Tahsilat Akışı (Stream)',
                    ),
                    Tab(
                      key: Key('tab_debt_aging'),
                      icon: Icon(Icons.hourglass_top, size: 20),
                      text: 'Borç Yaşlandırma (Aging)',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    PaymentStreamWidget(
                      controller: widget.controller,
                      initialUnitId: widget.initialUnitId,
                      isEmbedded: false,
                      autoLoad: false,
                    ),
                    DebtAgingWidget(
                      controller: widget.controller,
                      isEmbedded: false,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildKpiSummaryHeader() {
    final stream = widget.controller.paymentStream;
    final totalVol = stream?.totalVolume ?? Decimal.zero;
    final settledVol = stream?.settledVolume ?? Decimal.zero;
    final count = stream?.totalCount ?? 0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.primary.withValues(alpha: 0.12),
            AppColors.surface(context),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.account_balance,
                  color: AppColors.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'TOPLAM TAHSİLAT HACMİ',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    Text(
                      formatTry(totalVol),
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: AppColors.successText(context),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accentGreen.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle,
                      color: AppColors.accentGreen,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '$count İşlem',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.successText(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Otomatik Eşleşen',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formatTry(settledVol),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mutabakat Oranı',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '100% Güven',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryText(context),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mevzuat Uyumu',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'KMK Mad. 20',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.orange,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _buildVirmanNoticeBanner() => Container(
  padding: const EdgeInsets.all(12),
  decoration: BoxDecoration(
    color: Colors.indigo.withValues(alpha: 0.1),
    borderRadius: BorderRadius.circular(10),
    border: Border.all(
      color: Colors.indigo.withValues(alpha: 0.3),
    ),
  ),
  child: const Row(
    children: [
      Icon(SpIcons.info, color: Colors.indigo, size: 20),
      SizedBox(width: 10),
      Expanded(
        child: Text(
          'Kat malikinin fazla yatırdığı veya kiracıdan kalan avans bakiyesi, doğrudan dairenin ortak demirbaş/yatırım borçlarına mahsup edilir.',
          style: TextStyle(fontSize: 12),
        ),
      ),
    ],
  ),
);
