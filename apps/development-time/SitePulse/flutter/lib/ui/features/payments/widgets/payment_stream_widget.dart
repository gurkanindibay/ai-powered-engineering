part of '../views/payment_tracking_page.dart';

class PaymentStreamWidget extends StatefulWidget {
  final DashboardController controller;
  final String? initialUnitId;
  final bool isEmbedded;

  /// Whether mounting the widget requests the stream itself. Owners that load
  /// the stream for it (for example [PaymentTrackingPage], whose refresh button
  /// reloads both tabs) pass `false` so one user action sends one request.
  final bool autoLoad;

  const PaymentStreamWidget({
    super.key,
    required this.controller,
    this.initialUnitId,
    this.isEmbedded = false,
    this.autoLoad = true,
  });

  @override
  State<PaymentStreamWidget> createState() => _PaymentStreamWidgetState();
}

class _PaymentStreamWidgetState extends State<PaymentStreamWidget> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedChannel = 'ALL';
  String _selectedRole = 'ALL';
  String _selectedSettlement = 'ALL';

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadData();
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    await widget.controller.fetchPaymentStream(
      channel: _selectedChannel == 'ALL' ? null : _selectedChannel,
      payerRole: _selectedRole == 'ALL' ? null : _selectedRole,
      settlementStatus: _selectedSettlement == 'ALL'
          ? null
          : _selectedSettlement,
      unitId: widget.initialUnitId,
      search: _searchController.text.trim().isEmpty
          ? null
          : _searchController.text.trim(),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final stream = widget.controller.paymentStream;
    final unmatchedBank = widget.controller.unmatchedBankTransactions;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (unmatchedBank.isNotEmpty) ...[
          testId(
            'banner_unmatched_bank_transactions',
            Container(
              key: const Key('banner_unmatched_bank_transactions'),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.accentOrange.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.accentOrange.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.accentOrange.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      color: AppColors.accentOrange,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Banka Ekstresinde Eşleşme Bekleyen ${unmatchedBank.length} İşlem Var',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: AppColors.warningText(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'İçe aktarılan ekstredeki ödemeleri dairelerle eşleştirip canlı kasaya işleyin.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  testId(
                    'btn_resolve_unmatched_bank',
                    ElevatedButton(
                      key: const Key('btn_resolve_unmatched_bank'),
                      onPressed: () async {
                        await BankStatementReconciliationPage.open(
                          context,
                          controller: widget.controller,
                        );
                        _loadData();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.warningFill,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text('Eşleştirmeyi Çöz'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        // Filter bar
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              testId(
                'btn_stream_upload_bank_statement',
                OutlinedButton.icon(
                  key: const Key('btn_stream_upload_bank_statement'),
                  onPressed: () async {
                    await BankStatementReconciliationPage.open(
                      context,
                      controller: widget.controller,
                    );
                    _loadData();
                  },
                  icon: const Icon(
                    Icons.upload_file,
                    size: 14,
                    color: AppColors.accentCyan,
                  ),
                  label: Text(
                    'Ekstre Yükle / Eşleştir',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.primaryText(context),
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.accentCyan),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              testId(
                'filter_channel_chip',
                _buildFilterChip(
                  label:
                      'Kanal: ${PaymentTrackingPage.channelLabel(_selectedChannel)}',
                  icon: Icons.filter_alt,
                  onTap: _showChannelFilterDialog,
                ),
              ),
              const SizedBox(width: 8),
              testId(
                'filter_role_chip',
                _buildFilterChip(
                  label: 'Rol: ${PaymentTrackingPage.roleLabel(_selectedRole)}',
                  icon: Icons.person_outline,
                  onTap: _showRoleFilterDialog,
                ),
              ),
              const SizedBox(width: 8),
              _buildFilterChip(
                label:
                    'Durum: ${PaymentTrackingPage.settlementLabel(_selectedSettlement)}',
                icon: Icons.verified_outlined,
                onTap: _showSettlementFilterDialog,
              ),
              if (_selectedChannel != 'ALL' ||
                  _selectedRole != 'ALL' ||
                  _selectedSettlement != 'ALL') ...[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _selectedChannel = 'ALL';
                      _selectedRole = 'ALL';
                      _selectedSettlement = 'ALL';
                    });
                    _loadData();
                  },
                  child: const Text('Temizle', style: TextStyle(fontSize: 12)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Search textfield
        TextFormField(
          textInputAction: TextInputAction.search,
          controller: _searchController,
          decoration: InputDecoration(
            labelText: 'Ödeme ara',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            hintText: 'Sakin adı, daire no, makbuz no veya açıklama ara...',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
                    tooltip: 'Aramayı temizle',
                    icon: const Icon(SpIcons.close, size: 18),
                    onPressed: () {
                      _searchController.clear();
                      _loadData();
                    },
                  )
                : null,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            filled: true,
            fillColor: AppColors.surface(context),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.border(context)),
            ),
          ),
          onFieldSubmitted: (_) => _loadData(),
        ),
        const SizedBox(height: 12),
        if (widget.isEmbedded)
          _buildEntriesList(stream)
        else
          Expanded(child: _buildEntriesList(stream)),
      ],
    );

    return content;
  }

  Widget _buildEntriesList(PaymentStreamResponseDto? stream) {
    if (widget.controller.isPaymentStreamLoading) {
      return testId('payment_stream_loading', const SpSkeletonList());
    }
    if (widget.controller.paymentStreamError != null) {
      return testId(
        'payment_stream_error',
        SpErrorState(
          error: widget.controller.paymentStreamError,
          title: 'Tahsilat akışı yüklenemedi',
          message: 'Tahsilat kayıtları alınamadı. Site verileriniz değişmedi.',
          onRetry: _loadData,
        ),
      );
    }
    if (stream == null || stream.entries.isEmpty) {
      return testId(
        'payment_stream_empty',
        _buildEmptyState('Bu filtrelere uygun tahsilat kaydı bulunamadı.'),
      );
    }
    return ListView.separated(
      shrinkWrap: widget.isEmbedded,
      physics: widget.isEmbedded ? const NeverScrollableScrollPhysics() : null,
      itemCount: stream.entries.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final entry = stream.entries[index];
        return testId(
          'payment_entry_${entry.id}_${entry.payerRole}',
          _buildPaymentEntryCard(
            entry,
            paymentCancellationLabel(entry, stream.entries),
          ),
        );
      },
    );
  }

  Widget _buildFilterChip({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.surface(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppColors.primary),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.arrow_drop_down, size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentEntryCard(PaymentEntryDto entry, String? cancellation) {
    final isTenant = entry.payerRole == 'TENANT';
    final isCapitalDesc =
        (entry.description?.toUpperCase().contains('DEMİRBAŞ') ?? false) ||
        (entry.description?.toUpperCase().contains('ASANSÖR') ?? false) ||
        (entry.description?.toUpperCase().contains('ÇATI') ?? false);
    final isRentOffset = isTenant && isCapitalDesc;

    return buttonSemantics(
      child: InkWell(
        onTap: () => PaymentTrackingReceiptActions.openReceiptViewer(
          context,
          controller: widget.controller,
          identifier: entry.receiptNumber ?? entry.id.toString(),
        ),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: PaymentTrackingPage.channelColor(
                        entry.paymentChannel,
                      ).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      PaymentTrackingPage.channelIcon(entry.paymentChannel),
                      color: PaymentTrackingPage.channelColor(
                        entry.paymentChannel,
                      ),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              entry.unitLabel ?? entry.unitId,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(width: 6),
                            SpStatusBadge(
                              label: isTenant ? 'Kiracı' : 'Kat Maliki',
                              tone: isTenant ? SpTone.accent : SpTone.success,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          entry.payerName,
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
                        entry.isReversal
                            ? formatTry(-entry.amount)
                            : '+${formatTry(entry.amount)}',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: cancellation == null
                              ? AppColors.successText(context)
                              : AppColors.dangerText(context),
                          decoration: cancellation != null && !entry.isReversal
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (cancellation != null) ...[
                        const SizedBox(height: 2),
                        SpStatusBadge(label: cancellation, tone: SpTone.danger),
                      ],
                      const SizedBox(height: 2),
                      Text(
                        '${entry.paymentDate.day}.${entry.paymentDate.month}.${entry.paymentDate.year}',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (entry.settledPeriods.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final period in entry.settledPeriods)
                      SpStatusBadge(label: 'Dönem: $period', tone: SpTone.info),
                  ],
                ),
              ],
              if (entry.description != null &&
                  entry.description!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  entry.description!,
                  style: const TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  if (entry.receiptNumber != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.receipt_long,
                            size: 12,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '#${entry.receiptNumber}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primaryText(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (isRentOffset) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.purple.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: Colors.purple.withValues(alpha: 0.4),
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.assignment_turned_in,
                            size: 12,
                            color: Colors.purple,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Kira Mahsubu (KMK 20)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.purple,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const Spacer(),
                  const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(String msg) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.inbox_outlined,
              size: 48,
              color: AppColors.textSecondary(context).withValues(alpha: 0.5),
            ),
            const SizedBox(height: 12),
            Text(
              msg,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary(context)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showChannelFilterDialog() async {
    final choice = await showSpSelection<String>(
      context: context,
      title: 'Ödeme Kanalı Filtresi',
      options: const [
        'ALL',
        'VIRTUAL_IBAN',
        'BANK_STATEMENT',
        'CREDIT_CARD',
        'MANUAL_CASH',
        'INTER_LEDGER',
      ],
      labelOf: PaymentTrackingPage.channelLabel,
      selected: _selectedChannel,
      idOf: (v) => 'filter_channel_option_$v',
    );
    if (choice == null || choice == _selectedChannel || !mounted) return;
    setState(() => _selectedChannel = choice);
    _loadData();
  }

  Future<void> _showRoleFilterDialog() async {
    final choice = await showSpSelection<String>(
      context: context,
      title: 'Ödeyen Rolü Filtresi',
      options: const ['ALL', 'TENANT', 'OWNER'],
      labelOf: PaymentTrackingPage.roleLabel,
      selected: _selectedRole,
      idOf: (v) => 'filter_role_option_$v',
    );
    if (choice == null || choice == _selectedRole || !mounted) return;
    setState(() => _selectedRole = choice);
    _loadData();
  }

  Future<void> _showSettlementFilterDialog() async {
    final choice = await showSpSelection<String>(
      context: context,
      title: 'Mutabakat Durumu Filtresi',
      options: const ['ALL', 'SETTLED', 'UNMATCHED'],
      labelOf: PaymentTrackingPage.settlementLabel,
      selected: _selectedSettlement,
      idOf: (v) => 'filter_settlement_option_$v',
    );
    if (choice == null || choice == _selectedSettlement || !mounted) return;
    setState(() => _selectedSettlement = choice);
    _loadData();
  }
}
