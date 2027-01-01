import 'dart:async';

import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/l10n/joint_liability_strings.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';
import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/resident_year_statement_repository.dart';

import '../../domain/logging/app_logger.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import 'receipt_actions.dart';
import 'resident_self_service.dart';
import 'resident_year_statements.dart';
import 'statement_receipts.dart';
import 'statement_pending_changes.dart';
import 'widgets/joint_liability_note.dart';

part 'resident_statement_timeline_row.dart';
part 'resident_statement_jump.dart';

/// Hesap ekstresi: the signed-in debtor's open items aged by days overdue, the
/// accrued delay penalty, the advance balance and their receipts (as PDF).
class ResidentStatementPage extends StatefulWidget {
  final String unitId;
  final String subtitle;
  final PaymentsPhase2Repository? repository;

  /// Site staff read the statement; paying, disputing and virman requests are
  /// the resident's own actions and are not offered to them.
  final bool staffView;

  /// Read-only staff (accountant): no instructions, no receipt downloads.
  final bool readOnlyRole;

  /// A flat the resident has left: their own lines, with nothing to pay or ask.
  final bool historyOnly;

  /// Optional due ids preselected for payment when opening the statement.
  final Set<String> initialSelectedDueIds;

  const ResidentStatementPage({
    super.key,
    required this.unitId,
    required this.subtitle,
    this.repository,
    this.staffView = false,
    this.readOnlyRole = false,
    this.historyOnly = false,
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
  CardPaymentIntent? _checkout;
  Timer? _poll;
  String? _loadedUnitLabel;
  final _payKey = GlobalKey();
  final _advanceKey = GlobalKey();
  final _receiptsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _future = _loadStatement();
    // The card is approved in another tab, whose timers a browser may slow
    // down: ask again as soon as the resident returns.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        final checkout = _checkout;
        if (checkout == null || checkout.isFinished) return;
        _reload();
        _refreshCheckout();
      },
    );
  }

  Future<ResidentStatement> _loadStatement() async {
    final st = await _repo.statement(widget.unitId);
    if (mounted &&
        st.unitLabel.trim().isNotEmpty &&
        _loadedUnitLabel != st.unitLabel) {
      setState(() => _loadedUnitLabel = st.unitLabel);
    }
    return st;
  }

  /// Follows the checkout until the provider reports it paid or refused.
  void _followCheckout(CardPaymentIntent intent) {
    if (!mounted) return;
    setState(() => _checkout = intent);
    _poll?.cancel();
    // Polls for five minutes at most; a resume refreshes after that. A tick is
    // skipped while the last request is still running.
    var asking = false;
    _poll = Timer.periodic(const Duration(seconds: 2), (timer) async {
      if (timer.tick >= 150) timer.cancel();
      if (asking) return;
      asking = true;
      await _refreshCheckout();
      asking = false;
    });
  }

  Future<void> _refreshCheckout() async {
    final intentId = _checkout?.id;
    if (intentId == null) return;
    try {
      final next = await _repo.cardPayment(widget.unitId, intentId);
      // A slower answer must not undo a finished or a newer checkout.
      final current = _checkout;
      if (!mounted || current?.id != intentId || current!.isFinished) return;
      setState(() => _checkout = next);
      if (next.isFinished) {
        _poll?.cancel();
        _reload();
      }
    } catch (e) {
      // Transient: the next tick retries.
      AppLogger.warn('card payment status unavailable', tag: 'Payments');
    }
  }

  void _reload() => setState(() {
    _future = _loadStatement();
  });

  @override
  void dispose() {
    _poll?.cancel();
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
          staffView: widget.staffView,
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
      subtitle: _effectiveSubtitle,
      subtitleMaxLines: 2,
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
          final repo = _repo;
          final totalDebt = st.debtors.fold(
            Decimal.zero,
            (sum, debtor) => sum + debtor.totalOutstanding,
          );
          final totalAdvance = st.debtors.fold(
            Decimal.zero,
            (sum, debtor) => sum + debtor.advanceBalance,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tarih: ${st.asOf == null ? '-' : DateFormat('dd.MM.yyyy').format(st.asOf!)} · Yasal gecikme tazminatı bugüne kadar işletilmiştir (KMK m.20).',
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: SpFontSize.caption,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Dairenin toplam borcu: ${formatTry(totalDebt)} · Avans: ${formatTry(totalAdvance)}',
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: SpFontSize.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              if (!widget.staffView && !widget.readOnlyRole)
                const ResidentPrivacyButton(),
              if (!widget.readOnlyRole)
                testId(
                  'statement_export_button',
                  OutlinedButton.icon(
                    onPressed: () => downloadStatementPdf(
                      context,
                      widget.unitId,
                      asOf: st.asOf,
                      repository: widget.repository,
                    ),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Ekstreyi indir (PDF)'),
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  if (!widget.readOnlyRole)
                    testId(
                      'statement_jump_pay',
                      TextButton.icon(
                        key: const Key('statement_jump_pay'),
                        onPressed: () => _jumpTo(_payKey),
                        icon: const Icon(Icons.payments_outlined, size: 16),
                        label: const Text('Açık borçlar ve ödeme'),
                      ),
                    ),
                  if (st.receipts.any(movesAdvance) ||
                      st.advancePayouts.isNotEmpty ||
                      st.advanceCredits.isNotEmpty)
                    testId(
                      'statement_jump_advance',
                      TextButton.icon(
                        key: const Key('statement_jump_advance'),
                        onPressed: () => _jumpTo(_advanceKey),
                        icon: const Icon(
                          Icons.account_balance_wallet_outlined,
                          size: 16,
                        ),
                        label: const Text('Avans hareketleri'),
                      ),
                    ),
                  testId(
                    'statement_jump_receipts',
                    TextButton.icon(
                      key: const Key('statement_jump_receipts'),
                      onPressed: () => _jumpTo(_receiptsKey),
                      icon: const Icon(Icons.receipt_outlined, size: 16),
                      label: const Text('Makbuzlar'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (st.pendingChanges.isNotEmpty) ...[
                StatementPendingChanges(
                  changes: st.pendingChanges,
                  totalAfter: st.pendingTotalAfter,
                ),
                const SizedBox(height: 12),
              ],
              KeyedSubtree(
                key: _payKey,
                child: widget.readOnlyRole
                    ? const ReadOnlyStatementNote()
                    : widget.staffView
                    ? testId(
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
                    : (!widget.historyOnly ||
                          st.debtors.any((d) => d.openItems.isNotEmpty))
                    ? StatementSelfService(
                        unitId: widget.unitId,
                        statement: st,
                        onChanged: _reload,
                        onCheckoutOpened: _followCheckout,
                        checkout: _checkout,
                        initialSelectedDueIds: widget.initialSelectedDueIds,
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(height: 8),
              if (repo case final ResidentYearStatementRepository years
                  when !widget.staffView && !widget.readOnlyRole)
                ResidentYearStatements(
                  unitId: widget.unitId,
                  repository: years,
                  currentDebtors: st.debtors,
                ),
              for (final card in _debtorCards(st)) ...[
                card,
                const SizedBox(height: 14),
              ],
              if (st.receipts.any(movesAdvance) ||
                  st.advancePayouts.isNotEmpty ||
                  st.advanceCredits.isNotEmpty) ...[
                KeyedSubtree(
                  key: _advanceKey,
                  child: StatementAdvanceMovements(
                    receipts: st.receipts,
                    payouts: st.advancePayouts,
                    credits: st.advanceCredits,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              KeyedSubtree(
                key: _receiptsKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                    for (final r in st.receipts)
                      StatementReceiptRow(receipt: r),
                  ],
                ),
              ),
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

  /// Staff read about the resident, so the copy is not second person.
  final bool staffView;
  const _DebtorCard({
    required this.debtor,
    required this.unitLabel,
    required this.sectionIndex,
    required this.duplicateJointDueIds,
    required this.staffView,
  });

  @override
  Widget build(BuildContext context) {
    final roleKey = debtor.debtorType.toLowerCase();
    final idSuffix = sectionIndex == 0 ? '' : '_$sectionIndex';
    final role = debtor.isFormer
        ? (debtor.debtorType == 'TENANT' ? 'Önceki kiracı' : 'Önceki malik')
        : (debtor.debtorType == 'TENANT' ? 'Kiracı' : 'Kat maliki');
    final buckets = <(String, Decimal)>[
      if (debtor.currentDue > Decimal.zero)
        ('Vadesi gelmemiş', debtor.currentDue),
      if (debtor.overdue1To30 > Decimal.zero) ('1–30 gün', debtor.overdue1To30),
      if (debtor.overdue31To60 > Decimal.zero)
        ('31–60 gün', debtor.overdue31To60),
      if (debtor.overdue61To90 > Decimal.zero)
        ('61–90 gün', debtor.overdue61To90),
      if (debtor.overdue90Plus > Decimal.zero)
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
            if (debtor.totalOutstanding <= Decimal.zero &&
                jointTotal > Decimal.zero) ...[
              testId(
                'statement_joint_only$idSuffix',
                SpGuidanceCard(
                  icon: Icons.group_outlined,
                  title: JointLiabilityStrings.onlyBadge,
                  message: JointLiabilityStrings.onlyDebt(
                    formatTry(jointTotal),
                  ),
                  tone: SpTone.warning,
                ),
              ),
              const SizedBox(height: 10),
            ] else if (debtor.totalOutstanding <= Decimal.zero) ...[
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
                      staffView ? 'Borç yok' : 'Borcunuz yok',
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
            _statementLine(context, 'Anapara', debtor.principalOutstanding),
            _statementLine(
              context,
              'Gecikme tazminatı',
              debtor.penaltyOutstanding,
            ),
            _statementLine(
              context,
              'Toplam borç',
              debtor.totalOutstanding,
              bold: true,
              id: 'statement_total_$roleKey$idSuffix',
            ),
            if (jointTotal > Decimal.zero)
              Text(
                JointLiabilityStrings.excludedFromTotal,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: SpFontSize.caption,
                ),
              ),
            if (debtor.advanceBalance > Decimal.zero)
              _statementLine(
                context,
                'Avans bakiyesi',
                debtor.advanceBalance,
                id: 'statement_advance_$roleKey$idSuffix',
              ),
            if (debtor.heldAdvanceBalance > Decimal.zero)
              _statementLine(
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
                              DuesPeriodLifecycle.residentMonthTitle(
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
                                i.openingBalance
                                    ? openingDebtLabel
                                    : i.expenseType == 'CAPITAL_DUES'
                                    ? 'Demirbaş'
                                    : 'Aidat',
                                if ((i.effectiveDueDate ?? i.dueDate)
                                    case final due?)
                                  'vade ${DateFormat('dd.MM.yyyy').format(due)}',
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
            if (hasTenantJointLiability(debtor))
              jointLiabilityNote(context, owner: false),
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
              jointLiabilityNote(context, owner: true),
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
                _statementLine(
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
                                        _ =>
                                          AppStrings.jointLiabilityPaidNeutral,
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
}
