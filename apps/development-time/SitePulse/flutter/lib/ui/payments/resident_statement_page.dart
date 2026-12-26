import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';

import '../../domain/logging/app_logger.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import '../components/tr_formats.dart';
import '../design_system/sp_feedback.dart';
import 'receipt_actions.dart';
import 'resident_self_service.dart';

/// Hesap ekstresi: the signed-in debtor's open items aged by days overdue, the
/// accrued delay penalty, the advance balance and their receipts (as PDF).
class ResidentStatementPage extends StatefulWidget {
  final String unitId;
  final String subtitle;
  final PaymentsPhase2Repository? repository;

  /// Site staff read the statement; paying, disputing and virman requests are
  /// the resident's own actions and are not offered to them.
  final bool staffView;

  /// Optional due ids preselected for payment when opening the statement.
  final Set<String> initialSelectedDueIds;

  const ResidentStatementPage({
    super.key,
    required this.unitId,
    required this.subtitle,
    this.repository,
    this.staffView = false,
    this.initialSelectedDueIds = const {},
  });

  @override
  State<ResidentStatementPage> createState() => _ResidentStatementPageState();
}

class _ResidentStatementPageState extends State<ResidentStatementPage> {
  late Future<ResidentStatement> _future;

  PaymentsPhase2Repository get _repo =>
      widget.repository ?? RepositoryRegistry.paymentsPhase2();

  late final AppLifecycleListener _lifecycle;
  String? _awaitedIntent;

  @override
  void initState() {
    super.initState();
    _future = _repo.statement(widget.unitId);
    // The card is approved in another tab: reload when the resident returns.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        final intentId = _awaitedIntent;
        if (intentId == null) return;
        _reload();
        _reportRefusedPayment(intentId);
      },
    );
  }

  /// A payment the provider or the ledger refused would otherwise pass without
  /// a word: the debts simply stay as they were.
  Future<void> _reportRefusedPayment(String intentId) async {
    try {
      final intent = await _repo.cardPayment(widget.unitId, intentId);
      if (!mounted || !intent.isFinished) return;
      _awaitedIntent = null;
      if (intent.isFailed) {
        SpToast.error(
          context,
          'Ödeme tamamlanmadı: ${intent.failureReason ?? 'sağlayıcı reddetti'}',
        );
      }
    } catch (e) {
      AppLogger.warn('card payment status unavailable', tag: 'Payments');
    }
  }

  void _reload() => setState(() {
    _future = _repo.statement(widget.unitId);
  });

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// A role can have several sections since #295 (the current holder and the
  /// predecessors still owing), so each section carries an index in its widget
  /// ids. The current holder's section keeps the plain id.
  List<Widget> _debtorCards(ResidentStatement statement) {
    // The plain id always addresses the current holder of a role: a former
    // section never takes it, even on a vacant unit where no section is
    // current. Former sections are numbered from 1 in response order.
    final nextFormerIndex = <String, int>{};
    final currentSeen = <String>{};
    final ownDueIdsByPerson = <int, Set<String>>{};
    for (final debtor in statement.debtors) {
      final personId = debtor.liablePersonId;
      if (personId != null) {
        ownDueIdsByPerson
            .putIfAbsent(personId, () => <String>{})
            .addAll(debtor.openItems.map((item) => item.dueId));
      }
    }
    final cards = <Widget>[];
    for (final debtor in statement.debtors) {
      final isCurrent = !debtor.isFormer && currentSeen.add(debtor.debtorType);
      final int index;
      if (isCurrent) {
        index = 0;
      } else {
        index = nextFormerIndex[debtor.debtorType] ?? 1;
        nextFormerIndex[debtor.debtorType] = index + 1;
      }
      cards.add(
        _DebtorCard(
          debtor: debtor,
          unitLabel: statement.unitLabel,
          sectionIndex: index,
          duplicateJointDueIds: debtor.liablePersonId == null
              ? const <String>{}
              : ownDueIdsByPerson[debtor.liablePersonId] ?? const <String>{},
        ),
      );
    }
    return cards;
  }

  @override
  Widget build(BuildContext context) {
    return AppFullscreenPage(
      title: 'Hesap Ekstresi',
      subtitle: widget.subtitle,
      icon: const Icon(
        Icons.account_balance_wallet_outlined,
        color: AppColors.accentCyan,
      ),
      child: FutureBuilder<ResidentStatement>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snap.hasError) {
            return testId(
              'statement_error',
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Ekstre alınamadı: ${snap.error}',
                  style: TextStyle(color: AppColors.dangerText(context)),
                ),
              ),
            );
          }
          final st = snap.data!;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tarih: ${st.asOf == null ? '-' : DateFormat('dd.MM.yyyy').format(st.asOf!)} · Gecikme tazminatı bugüne kadar işletilmiştir (KMK 20).',
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: SpFontSize.caption,
                ),
              ),
              const SizedBox(height: 8),
              testId(
                'statement_export_button',
                OutlinedButton.icon(
                  onPressed: () => downloadStatementPdf(
                    context,
                    widget.unitId,
                    repository: widget.repository,
                  ),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Ekstreyi indir (PDF)'),
                ),
              ),
              const SizedBox(height: 12),
              for (final card in _debtorCards(st)) ...[
                card,
                const SizedBox(height: 14),
              ],
              if (widget.staffView)
                testId(
                  'statement_staff_note',
                  const SpGuidanceCard(
                    icon: Icons.visibility_outlined,
                    title: 'Yönetim görünümü',
                    message:
                        'Ödeme, itiraz ve virman talebini sakin kendi '
                        'hesabından yapar. Elden alınan ödemeyi Aidat '
                        'Yönetimi ekranındaki "Tahsilat Gir" ile kaydedin.',
                  ),
                )
              else
                StatementSelfService(
                  unitId: widget.unitId,
                  statement: st,
                  onChanged: _reload,
                  onCheckoutOpened: (intentId) => _awaitedIntent = intentId,
                  initialSelectedDueIds: widget.initialSelectedDueIds,
                ),
              if (st.receipts.any(_movesAdvance)) ...[
                const SizedBox(height: 14),
                _AdvanceMovements(receipts: st.receipts),
              ],
              const SizedBox(height: 14),
              Text(
                'Makbuzlar',
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: SpFontSize.title,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              if (st.receipts.isEmpty)
                Text(
                  'Henüz makbuz yok.',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: SpFontSize.body,
                  ),
                ),
              for (final r in st.receipts) _ReceiptRow(receipt: r),
            ],
          );
        },
      ),
    );
  }
}

class _DebtorCard extends StatelessWidget {
  final StatementDebtor debtor;
  final String unitLabel;
  final int sectionIndex;
  final Set<String> duplicateJointDueIds;
  const _DebtorCard({
    required this.debtor,
    required this.unitLabel,
    required this.sectionIndex,
    required this.duplicateJointDueIds,
  });

  @override
  Widget build(BuildContext context) {
    final roleKey = debtor.debtorType.toLowerCase();
    final idSuffix = sectionIndex == 0 ? '' : '_$sectionIndex';
    final role = debtor.isFormer
        ? (debtor.debtorType == 'TENANT' ? 'Önceki kiracı' : 'Önceki malik')
        : (debtor.debtorType == 'TENANT' ? 'Kiracı' : 'Kat maliki');
    final buckets = <(String, Decimal)>[
      ('Vadesi gelmemiş', debtor.currentDue),
      ('1–30 gün', debtor.overdue1To30),
      ('31–60 gün', debtor.overdue31To60),
      ('61–90 gün', debtor.overdue61To90),
      ('90+ gün', debtor.overdue90Plus),
    ];
    final jointItems = debtor.jointlyLiableOpenItems
        .where((item) => !duplicateJointDueIds.contains(item.dueId))
        .toList();
    final jointTotal = jointItems.fold(
      Decimal.zero,
      (total, item) => total + item.totalOutstanding,
    );
    return testId(
      'statement_debtor_$roleKey$idSuffix',
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${debtor.name} · $role',
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            if (debtor.totalOutstanding <= Decimal.zero) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accentGreen.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.accentGreen.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      size: 16,
                      color: AppColors.accentGreen,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Borcunuz yok',
                      style: TextStyle(
                        color: AppColors.successText(context),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ] else ...[
              Text(
                debtor.penaltyOutstanding > Decimal.zero
                    ? AppStrings.statementPrincipalAgingExclPenalty
                    : AppStrings.statementPrincipalAging,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: SpFontSize.caption,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (label, amount) in buckets)
                    Container(
                      width: 120,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.surface(context),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border(context)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: SpFontSize.caption,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            formatTry(amount),
                            style: TextStyle(
                              color: AppColors.textPrimary(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            _line(context, 'Anapara', debtor.principalOutstanding),
            _line(context, 'Gecikme tazminatı', debtor.penaltyOutstanding),
            _line(
              context,
              'Toplam borç',
              debtor.totalOutstanding,
              bold: true,
              id: 'statement_total_$roleKey$idSuffix',
            ),
            if (debtor.advanceBalance > Decimal.zero)
              _line(
                context,
                'Avans bakiyesi',
                debtor.advanceBalance,
                id: 'statement_advance_$roleKey$idSuffix',
              ),
            if (debtor.heldAdvanceBalance > Decimal.zero)
              _line(
                context,
                'Bu bölümde tutulan avans · $unitLabel',
                debtor.heldAdvanceBalance,
              ),
            if (debtor.openItems.isNotEmpty) ...[
              const Divider(height: 20),
              for (final i in debtor.openItems)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              DuesPeriodLifecycle.monthTitle(
                                i.period,
                                i.periodStatus,
                              ),
                              style: TextStyle(
                                color: AppColors.textPrimary(context),
                                fontSize: SpFontSize.body,
                              ),
                            ),
                            Text(
                              [
                                i.expenseType == 'CAPITAL_DUES'
                                    ? 'Demirbaş'
                                    : 'Aidat',
                                if (i.dueDate != null)
                                  'vade ${DateFormat('dd.MM.yyyy').format(i.dueDate!)}',
                                if (i.chargeCreatedLate) 'borç geç oluşturuldu',
                                if (i.daysOverdue > 0)
                                  '${i.daysOverdue} gün gecikme',
                                if (i.operatingBudgetId != null)
                                  'işletme projesi #${i.operatingBudgetId}',
                                if (i.limitationWarning)
                                  '5 yıllık zamanaşımı riski',
                                if (debtor.debtorType == 'TENANT' &&
                                    i.isJointlyLiable)
                                  AppStrings.statementSharedWithOwner,
                              ].join(' · '),
                              style: TextStyle(
                                color: i.limitationWarning
                                    ? AppColors.warningText(context)
                                    : AppColors.textSecondary(context),
                                fontSize: SpFontSize.caption,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        formatTry(i.totalOutstanding),
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: SpFontSize.body,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (debtor.timeline.isNotEmpty) ...[
              const Divider(height: 20),
              Text(
                'Dönem hareketleri',
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: SpFontSize.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (final entry in debtor.timeline) _timelineRow(context, entry),
            ],
            if (debtor.debtorType == 'OWNER' &&
                (jointTotal > Decimal.zero ||
                    debtor.jointlyLiablePaidItems.isNotEmpty)) ...[
              const Divider(height: 20),
              Text(
                'Kiracı borçlarında müşterek sorumluluk',
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: SpFontSize.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              for (final item in jointItems)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.period,
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: SpFontSize.body,
                          ),
                        ),
                      ),
                      Text(
                        formatTry(item.totalOutstanding),
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: SpFontSize.body,
                        ),
                      ),
                    ],
                  ),
                ),
              if (jointTotal > Decimal.zero)
                _line(
                  context,
                  'Müşterek sorumluluk toplamı',
                  jointTotal,
                  bold: true,
                  id: 'statement_joint_liability_total$idSuffix',
                ),
              ...() {
                final dueRowCounts = <String, int>{};
                return [
                  for (final paid in debtor.jointlyLiablePaidItems)
                    testId(
                      'statement_joint_paid_${paid.dueId}_${dueRowCounts[paid.dueId] = (dueRowCounts[paid.dueId] ?? -1) + 1}',
                      Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                paid.period,
                                style: TextStyle(
                                  color: AppColors.textSecondary(context),
                                  fontSize: SpFontSize.body,
                                ),
                              ),
                              Text(
                                [
                                  switch (paid.paidByRole) {
                                    'OWNER' =>
                                      AppStrings.jointLiabilityPaidByOwner,
                                    'TENANT' =>
                                      AppStrings.jointLiabilityPaidByTenant,
                                    _ => AppStrings.jointLiabilityPaidNeutral,
                                  },
                                  if (paid.paidAt != null)
                                    DateFormat('dd.MM.yyyy')
                                        .format(paid.paidAt!),
                                ].join(' · '),
                                style: TextStyle(
                                  color: AppColors.successText(context),
                                  fontSize: SpFontSize.caption,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          formatTry(paid.amountPaid),
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: SpFontSize.body,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                ];
              }(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _timelineRow(BuildContext context, StatementPeriodEntry entry) {
    final headerStyle = TextStyle(
      color: AppColors.textSecondary(context),
      fontSize: SpFontSize.caption,
    );
    final valueStyle = TextStyle(
      color: AppColors.textPrimary(context),
      fontSize: SpFontSize.caption,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget cell(String label, Decimal amount) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: headerStyle),
          Text(formatTry(amount), style: valueStyle),
        ],
      ),
    );
    return testId(
      'statement_period_${entry.dueId}',
      Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.surface(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.period,
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: SpFontSize.body,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                cell('Tahakkuk', entry.principalCharged),
                cell('Gecikme', entry.penaltyCharged),
                cell('Ödenen', entry.paid),
                cell('Kalan', entry.outstanding),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(
    BuildContext context,
    String label,
    Decimal amount, {
    bool bold = false,
    String? id,
  }) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          runAlignment: WrapAlignment.spaceBetween,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            Text(
              label,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: SpFontSize.body,
              ),
            ),
            Text(
              formatTry(amount),
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: SpFontSize.body,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
    return id == null
        ? row
        : testId(id, row, label: '$label ${formatTry(amount)}');
  }
}

class _ReceiptRow extends StatelessWidget {
  final StatementReceipt receipt;
  const _ReceiptRow({required this.receipt});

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
    final months = _months.isEmpty ? 'Avans' : _months;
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
                ('Ödenen ay', _months.isEmpty ? 'Avans' : _months),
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
                onPressed: () =>
                    downloadReceiptPdf(ctx, receipt.receiptNumber),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('PDF indir'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

bool _movesAdvance(StatementReceipt receipt) =>
    (receipt.advanceChange ?? Decimal.zero) != Decimal.zero;

/// Top-ups and offsets behind the advance balance shown above (#1751).
class _AdvanceMovements extends StatelessWidget {
  final List<StatementReceipt> receipts;
  const _AdvanceMovements({required this.receipts});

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
        for (final receipt in receipts.where(_movesAdvance))
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              receipt.isReversal
                  ? 'İptal / iade'
                  : receipt.isAdvanceOffset
                  ? 'Avanstan mahsup'
                  : 'Avans yükleme',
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
      ],
    ),
  );
}
