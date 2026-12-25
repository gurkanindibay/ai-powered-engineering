import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:intl/intl.dart';

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart' show ResidentStatement, budgetCategories;
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse/platform_env.dart';
import '../components/dues/billing_period_close_controller.dart';
import '../components/dues/reopen_approval_confirm.dart';
import '../components/dues/reopen_status_widgets.dart';
import '../components/issue_report_list.dart';
import '../components/money_breakdown_card.dart';
import '../components/audit_labels.dart';
import '../components/tr_formats.dart';
import '../features/dues_governance/views/accrual_corrections_page.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import '../navigation/sub_view.dart';
import '../components/sp_dialog_pages.dart';
import '../components/step_up_prompt.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse/ui/design_system/sp_filter_chip.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'finance/adjustment_approvals.dart';
import 'finance/adjustment_workflows.dart';
import 'finance/dunning_workflows.dart';
import 'finance/expense_workflows.dart';
import 'finance/finance_workflow.dart' show managerAddsRecords;
import 'finance/ledger_workflows.dart';
import 'finance/retention_workflows.dart';
import 'finance/virman_request_rows.dart';
import '../features/finance_operations/assembly_workflow.dart';
import '../features/finance_operations/bank_workflows.dart';
import '../features/finance_operations/company_workflow.dart';
import '../features/finance_operations/finance_workflow.dart';
import '../features/finance_operations/site_finance_workflows.dart';

import 'accountant_queues_section.dart';
import 'advance_exit_settlement_queue.dart';
import 'seller_pays_override_queue.dart';
import 'payment_trace_section.dart';
import 'widgets/finance_hub_collections_cards.dart';
import 'widgets/finance_hub_widgets.dart';

/// The manager's finance desk (SPEC-009): expenses with four-eyes approval,
/// the derived ledger and yearly account report, collections and payment
/// plans, resident requests, the decisions book, analytics and the KVKK log.

typedef _RequestsData = (
  List<VirmanRequestItem>,
  List<DisputeItem>,
  List<PeriodReopenRequest>,
  Map<String, ReopenImpact>,
);

class FinanceHubPage extends StatelessWidget {
  final String siteName;
  final PaymentsPhase3Repository? repository;
  final FinanceSection initialSection;
  final bool accountant;
  final bool readOnly;
  final String? siteId;
  const FinanceHubPage({super.key, required this.siteName, this.repository, this.initialSection = FinanceSection.expenses, this.accountant = false, this.readOnly = false, this.siteId});

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
        title: 'Finans Masası',
        subtitle: siteName,
        icon: const Icon(Icons.account_balance_outlined, color: AppColors.accentCyan),
        child: FinanceHubView(repository: repository, initialSection: initialSection, accountant: accountant, readOnly: readOnly, siteId: siteId),
      );
}

/// The finance desk's content. [readOnly] is the auditor's (denetçi) view: the
/// books, collections, decisions, analytics and the access log, with expense
/// approval but no other changes and no resident requests.
class FinanceHubView extends StatefulWidget {
  final bool readOnly;
  final bool accountant;
  final FinanceDueLookup? loadDues;
  final PaymentsPhase3Repository? repository;
  final PaymentsRepository? payments;
  final FinanceSection initialSection;
  final String? siteId;
  const FinanceHubView({super.key, this.readOnly = false, this.accountant = false, this.loadDues, this.repository, this.payments, this.initialSection = FinanceSection.expenses, this.siteId});

  @override
  State<FinanceHubView> createState() => _FinanceHubViewState();
}

enum FinanceSection {
  expenses,
  ledger,
  collections,
  requests,
  corrections,
  assembly,
  analytics,
  kvkk,
  operations,
}

extension on FinanceSection {
  String get label => switch (this) {
        FinanceSection.expenses => 'Giderler',
        FinanceSection.ledger => 'Defter',
        FinanceSection.collections => 'Tahsilat',
        FinanceSection.requests => 'Talepler',
        FinanceSection.corrections => 'Düzeltmeler',
        FinanceSection.assembly => 'Karar defteri',
        FinanceSection.analytics => 'Analiz',
        FinanceSection.kvkk => 'KVKK',
        FinanceSection.operations => 'Finans işlemleri',
      };
}

class _FinanceHubViewState extends State<FinanceHubView> {
  late FinanceSection _selectedSection = widget.initialSection;
  FinanceSection get _section => _canOpen(_selectedSection)
      ? _selectedSection
      : FinanceSection.expenses;
  int _reload = 0;
  ValueNotifier<String?>? _view;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final view = SubViewScope.maybeOf(context);
    if (view == _view) return;
    _view?.removeListener(_followView);
    _view = view?..addListener(_followView);
    _followView();
  }

  @override
  void dispose() {
    _view?.removeListener(_followView);
    super.dispose();
  }

  /// Selects the section the URL names; a pushed page's URL keeps the section
  /// that opens it.
  void _followView() {
    final name = _view?.value;
    final section = switch (name) {
      null || 'vendors' || 'invoice-limit' => FinanceSection.expenses,
      _ => FinanceSection.values.asNameMap()[name],
    };
    if (section != null && section != _selectedSection) {
      setState(() => _selectedSection = section);
    }
  }

  void _selectSection(FinanceSection section) {
    setState(() => _selectedSection = section);
    _view?.value = section == FinanceSection.expenses ? null : section.name;
  }

  PaymentsPhase3Repository get _repo =>
      widget.repository ?? RepositoryRegistry.paymentsPhase3();

  void _refresh() => setState(() => _reload++);

  /// A reopen approval refused with RC-7 cannot be widened from here, so the
  /// text points to where the month and its later months are requested (FB-3).
  String _errorText(Object error) {
    final refusal = PeriodRefusalCatalogue.resolve(error.toString());
    if (refusal?.code == PeriodRefusalCode.rc7) {
      return '${refusal!.messageTr} Bu talebi reddedip aidat dönemleri tablosundan birlikte isteyin.';
    }
    return AppStrings.userErrorMessage(error);
  }

  Future<void> _run(
    Future<void> Function() action,
    String success, {
    String? stepUpReason,
  }) async {
    try {
      await action();
      if (!mounted) return;
      SpToast.success(context, success);
      _refresh();
    } on ApiException catch (e) {
      if (e.code == 'STEP_UP_REQUIRED' && mounted) {
        final verified = await showStepUpPrompt(
          context,
          reason: stepUpReason ?? 'Bu onay için şifrenizi doğrulayın.',
        );
        if (!verified || !mounted) return;
        try {
          await action();
          if (!mounted) return;
          SpToast.success(context, success);
          _refresh();
          return;
        } catch (retryError) {
          if (mounted) SpToast.error(context, _errorText(retryError));
          return;
        }
      }
      if (mounted) SpToast.error(context, _errorText(e));
    } catch (e) {
      if (mounted) SpToast.error(context, _errorText(e));
    }
  }

  bool get _manage => !widget.readOnly && !widget.accountant;
  bool get _adjustments => _manage || widget.accountant;

  bool _canOpen(FinanceSection section) => switch (section) {
    // The auditor decides period reopen requests (dual control).
    FinanceSection.requests => _manage || widget.readOnly,
    // The accountant reads the heating split (#1796).
    FinanceSection.operations => _manage || widget.accountant,
    FinanceSection.kvkk => !widget.accountant,
    _ => true,
  };

  Future<ResidentStatement> _statement(String unitId) =>
      widget.loadDues?.call(unitId) ?? RepositoryRegistry.paymentsPhase2().statement(unitId);

  Future<void> _notice(String dueId) => _download(
    () => _repo.noticeLetterPdf(dueId),
    'ihtarname-$dueId.pdf',
  );

  @override
  Widget build(BuildContext context) {
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            explicitChildNodes: true,
            role: SemanticsRole.tabBar,
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final s in FinanceSection.values.where(_canOpen))
                  SpFilterChip(
                    id: 'finance_tab_${s.name}',
                    label: s.label,
                    selected: _section == s,
                    onSelected: () => _selectSection(s),
                    tab: true,
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          KeyedSubtree(key: ValueKey('${_section.name}-$_reload'), child: _body()), // testid-lint: ignore
        ],
    );
  }

  Widget _body() => switch (_section) {
        FinanceSection.expenses => FinanceHubLoader<List<ExpenseItem>>(load: _repo.expenses, build: (context, rows) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExpenseWorkflowActions(repository: _repo, canManage: _manage, refreshExpenses: _refresh),
            if (_manage) ...[
              const SizedBox(height: AppSpacing.md),
              financeAction('finance_expenses_heat', 'Isınma gideri paylaşımı', () =>
                showHeatPeriods(this.context, RepositoryRegistry.financeOperations())),
            ],
            const SizedBox(height: AppSpacing.md),
            _expenses(context, rows),
          ],
        )),
        FinanceSection.ledger => FinanceHubLoader<TrialBalanceData>(load: _repo.trialBalance, build: _ledger),
        FinanceSection.collections => FinanceHubLoader<(List<CaseItem>, List<PlanItem>, List<AdjustmentItem>)>(
            load: () async => (await _repo.cases(), await _repo.plans(), await _repo.adjustments()),
            build: _collections,
          ),
        FinanceSection.requests => FinanceHubLoader<_RequestsData>(load: _loadRequests, build: _requests),
        FinanceSection.corrections => AccrualCorrectionsView(readOnly: widget.readOnly),
        FinanceSection.assembly => FinanceHubLoader<List<DecisionItem>>(load: _repo.decisions, build: _decisions),
        FinanceSection.analytics => FinanceHubLoader<CollectionAnalyticsData>(load: _repo.analytics, build: _analytics),
        FinanceSection.kvkk => FinanceHubLoader<List<AccessLogItem>>(load: _repo.accessLog, build: _kvkk),
        FinanceSection.operations when widget.accountant => financeActions([
              financeAction('finance_ops_heat', 'Isınma gideri', () =>
                showHeatPeriods(context, RepositoryRegistry.financeOperations(), readOnly: true)),
            ]),
        FinanceSection.operations => financeActions([
              financeAction('finance_ops_leases', 'Kira sözleşmeleri', () =>
                showLeases(context, RepositoryRegistry.financeOperations())),
              financeAction('finance_ops_bank_feeds', 'Banka akışları', () =>
                showBankFeeds(context, RepositoryRegistry.financeOperations(),
                  paymentProfiles: RepositoryRegistry.payments())),
              financeAction('finance_ops_heat', 'Isınma gideri', () =>
                showHeatPeriods(context, RepositoryRegistry.financeOperations())),
              financeAction('finance_ops_assembly', 'Kurul toplantıları', () =>
                showMeetings(context, RepositoryRegistry.financeOperations())),
              financeAction('finance_ops_portfolio', 'Şirket portföyü', () =>
                showPortfolio(context, RepositoryRegistry.financeOperations())),
            ]),
      };

  // ---- expenses ----------------------------------------------------------

  Widget _expenses(BuildContext context, List<ExpenseItem> rows) {
    if (rows.isEmpty) {
      return SpGuidanceCard(
        icon: Icons.receipt_outlined,
        title: 'Gider faturası yok',
        message: 'Tedarikçi faturaları kaydedildiğinde onay ve ödeme burada izlenir. Kaydeden kişi faturayı onaylayamaz; limit üstü faturalar denetçi onayı da ister.${_manage ? '' : ' $managerAddsRecords'}',
      );
    }
    return Column(children: [
      for (final e in rows)
        FinanceHubRow(
          id: 'expense_${e.id}',
          title: '${e.vendorName} · ${e.invoiceNumber}',
          subtitle: '${budgetCategories[e.category] ?? 'Diğer'} · açık ${formatTry(e.open)}${e.needsAuditor ? ' · denetçi onayı bekleniyor' : ''}',
          amount: e.total,
          badge: SpStatusBadge(label: recordStatusLabel(e.status), tone: _tone(e.status)),
          actions: [
            if (!widget.accountant && e.status == 'PENDING_APPROVAL') ...[
              // The read-only auditor desk offers approval only where the server accepts it (#1830).
              if (!widget.readOnly || e.auditorMayApprove)
                FinanceHubAction('expense_approve_${e.id}', 'Onayla', () => _run(() => _repo.approveExpense(e.id), 'Onay kaydedildi.')),
              FinanceHubAction('expense_reject_${e.id}', 'Reddet', () async {
                final reason = await showSpTextPrompt(context: context, title: 'Faturayı reddet', label: 'Gerekçe');
                if (reason != null) await _run(() => _repo.rejectExpense(e.id, reason), 'Fatura reddedildi.');
              }),
            ],
            if (_manage && (e.status == 'APPROVED' || e.status == 'PARTIALLY_PAID'))
              FinanceHubAction('expense_pay_${e.id}', 'Kalanı öde', () => _run(() => _repo.payExpense(e.id, e.open), 'Ödeme kaydedildi.')),
          ],
        ),
    ]);
  }

  // ---- ledger ------------------------------------------------------------

  Widget _ledger(BuildContext context, TrialBalanceData tb) {
    final year = DateTime.now().year;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: AppSpacing.xl, runSpacing: AppSpacing.md, children: [
          SpMetricValue(label: 'Toplam borç', value: formatTry(tb.totalDebit)),
          SpMetricValue(label: 'Toplam alacak', value: formatTry(tb.totalCredit)),
          SpMetricValue(label: 'Mizan', value: tb.balanced ? 'Denk' : 'Denk değil', tone: tb.balanced ? SpTone.success : SpTone.danger),
        ]),
        const SizedBox(height: AppSpacing.md),
        testId('finance_account_report_pdf', OutlinedButton.icon(
          key: const Key('finance_account_report_pdf'),
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: Text('$year hesap raporu (KMK 35)'),
          onPressed: () => _download(() => _repo.accountReportPdf(year), 'hesap-raporu-$year.pdf'),
        )),
        const SizedBox(height: AppSpacing.md),
        LedgerWorkflowActions(repository: _repo, canManage: _manage, refreshLedger: _refresh),
        const SizedBox(height: AppSpacing.md),
        const Text('Bütçe, yedek akçe ve KMK 35 hesap raporu genel kurulda numaralı bir karara bağlanır.'),
        testId('finance_ledger_assembly_link', TextButton.icon(
          key: const Key('finance_ledger_assembly_link'),
          icon: const Icon(Icons.gavel_outlined),
          label: const Text('Karar defteri'),
          onPressed: () => _selectSection(FinanceSection.assembly),
        )),
        const SizedBox(height: AppSpacing.md),
        _trialBalanceLine(context, '', 'Hesap', _trialColumns),
        for (final r in tb.rows)
          testId('trial_balance_${r.code}', InkWell(
            key: Key('trial_balance_${r.code}'),
            onTap: () => openAccountJournal(context, repository: _repo, code: r.code, name: r.name),
            child: _trialBalanceLine(context, r.code, r.name, [
              formatTry(r.debit),
              formatTry(r.credit),
              formatTry(r.balance),
            ]),
          )),
      ],
    );
  }

  static const _trialColumns = ['Borç', 'Alacak', 'Bakiye'];

  /// Money never wraps: narrow screens list each figure on its own line.
  Widget _trialBalanceLine(BuildContext context, String code, String name, List<String> figures) {
    final codeStyle = TextStyle(color: AppColors.textSecondary(context), fontSize: SpFontSize.caption);
    final nameStyle = TextStyle(color: AppColors.textPrimary(context), fontSize: SpFontSize.body);
    final figureStyle = TextStyle(color: AppColors.textPrimary(context), fontSize: SpFontSize.caption, fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth >= AppBreakpoints.compactList) {
          return Row(children: [
            SizedBox(width: 40, child: Text(code, style: codeStyle)),
            Expanded(flex: 2, child: Text(name, style: nameStyle)),
            for (final figure in figures)
              Expanded(child: Text(figure, textAlign: TextAlign.end, maxLines: 1, softWrap: false, style: figureStyle)),
          ]);
        }
        // The column header row has no code and is not needed here.
        if (code.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$code  $name', style: nameStyle),
          for (var i = 0; i < figures.length; i++)
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(_trialColumns[i], style: codeStyle),
              Text(figures[i], maxLines: 1, softWrap: false, style: figureStyle),
            ]),
          const Divider(height: AppSpacing.md),
        ]);
      }),
    );
  }

  Future<void> _download(Future<List<int>> Function() load, String filename) async {
    try {
      final bytes = await load();
      final saved = downloadBytes(filename, bytes, 'application/pdf');
      if (!mounted) return;
      saved ? SpToast.success(context, '$filename indirildi.') : SpToast.warning(context, 'PDF indirme bu platformda desteklenmiyor.');
    } catch (e) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(e));
    }
  }

  // ---- collections ---------------------------------------------------------

  Widget _collections(BuildContext context, (List<CaseItem>, List<PlanItem>, List<AdjustmentItem>) data) {
    final (cases, plans, adjustments) = data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.accountant)
          AccountantQueuesSection(payments: widget.payments, collections: _repo, siteId: widget.siteId)
        else if (widget.readOnly)
          PaymentTraceSection(repository: widget.payments),
        if (widget.readOnly || widget.accountant) const SizedBox(height: AppSpacing.lg),
        if (_manage) testId('finance_run_dunning', FilledButton.icon(
          key: const Key('finance_run_dunning'),
          icon: const Icon(Icons.notifications_active_outlined),
          label: const Text('Hatırlatma planını çalıştır'),
          onPressed: () async {
            try {
              final plan = await _repo.runDunning(preview: true);
              if (!mounted) return;
              final planned = (plan['planned'] as List? ?? const []).cast<Map<String, dynamic>>();
              if (planned.isEmpty) {
                SpToast.info(this.context, 'Gönderilecek hatırlatma yok. ${plan['paused'] ?? 0} borç beklemede.');
                return;
              }
              final confirmed = await showSpConfirmDialog(
                this.context,
                title: '${planned.length} hatırlatma gönderilsin mi?',
                message: planned.map(plannedReminderLine).join('\n'),
                confirmLabel: 'Gönder',
                confirmKey: 'finance_run_dunning_confirm',
              );
              if (!confirmed) return;
              final r = await _repo.runDunning();
              if (!mounted) return;
              SpToast.info(this.context, '${r['sent']} gönderildi, ${r['blocked']} engellendi (KVKK), ${r['paused']} beklemede.');
            } catch (e) {
              if (mounted) SpToast.error(this.context, AppStrings.userErrorMessage(e));
            }
          },
        )),
        const SizedBox(height: AppSpacing.lg),
        DunningWorkflowActions(
          repository: _repo, canManage: _manage, downloadNotice: _notice, loadDues: _statement,
        ),
        _heading(context, 'Takip dosyaları'),
        if (cases.isEmpty) _empty(context, 'Açık takip dosyası yok.'),
        for (final c in cases)
          FinanceHubRow(
            id: 'case_${c.id}',
            title: '${c.unitLabel} · ${c.debtorType == 'TENANT' ? 'Kiracı' : 'Kat maliki'}',
            subtitle: [
              if (!c.evidenceReady)
                'Hukuki dayanak eksik: İcra takibi ve delil dosyası için onaylı işletme projesi, demirbaş/yatırım projesi veya ısınma paylaşım kaydı gerekli',
              if (c.kmk25) 'KMK 25 eşiği',
              if (c.limitationWarnings > 0) 'zamanaşımı uyarısı',
              if (c.lawyerName != null) c.lawyerName!,
            ].join(' · '),
            amount: c.outstanding,
            badge: SpStatusBadge(label: c.statusLabel, tone: _caseTone(c.status)),
            actions: [
              if (_manage && c.nextStatus != null)
                FinanceHubAction('case_advance_${c.id}', c.nextStatusLabel!, () async {
                  String? lawyer;
                  if (c.nextStatus == 'LAWYER_ASSIGNED') {
                    lawyer = await showSpTextPrompt(context: context, title: 'Avukat ata', label: 'Avukat adı');
                    if (lawyer == null) return;
                  }
                  await _run(() => _repo.advanceCase(c.id, c.nextStatus!, lawyerName: lawyer), 'Dosya güncellendi.');
                }),
              if (c.evidenceReady)
                FinanceHubAction('case_pack_${c.id}', 'Delil dosyası', () => _download(() => _repo.evidencePackPdf(c.id), 'delil-dosyasi-${c.id}.pdf')),
              if (!c.evidenceReady)
                FinanceHubAction('case_evidence_guide_${c.id}', 'Hukuki dayanak rehberi', () => _showEvidenceGuidance(context, c)),
            ],
          ),
        const SizedBox(height: AppSpacing.lg),
        _heading(context, 'Ödeme planları'),
        if (plans.isEmpty) _empty(context, 'Ödeme planı yok.'),
        for (final p in plans)
          PaymentPlanCard(
            plan: p,
            statusTone: _planTone(p.status),
            installmentTone: _installmentTone,
            onDecide: (approve) => _run(
              () => _repo.decidePaymentPlan(p.id, approve),
              approve ? 'Plan onaylandı.' : 'Plan reddedildi.',
              stepUpReason: 'Taksit planı onayı için şifrenizi doğrulayın.',
            ),
          ),
        const SizedBox(height: AppSpacing.lg),
        _heading(context, 'Vazgeçme ve silme onayları'),
        if (_adjustments) AdjustmentRequestEntry(repository: _repo, accountant: widget.accountant, loadDues: widget.loadDues ?? (id) => RepositoryRegistry.paymentsPhase2().openDues(id), onSaved: _refresh),
        AdjustmentApprovals(
          items: adjustments,
          canDecide: _adjustments,
          onDecide: (item, approve, note) => _run(
            () => _repo.decideAdjustment(item.id, approve, note: note),
            approve ? 'Onaylandı.' : 'Reddedildi.',
            stepUpReason: approve
                ? 'Tek yönetici onayı için şifrenizi doğrulayın.'
                : null,
          ),
        ),
      ],
    );
  }

  // ---- requests ----------------------------------------------------------

  Future<_RequestsData> _loadRequests() async {
    // Resident requests are the manager's; the auditor only decides reopens.
    final virman = _manage ? await _repo.siteVirmanRequests() : <VirmanRequestItem>[];
    final disputes = _manage ? await _repo.siteDisputes() : <DisputeItem>[];
    final reopens = await _repo.periodReopenRequests();
    final impacts = <String, ReopenImpact>{};
    for (final r in reopens.where((r) => r.isPending)) {
      try {
        impacts[r.id] = await _repo.reopenImpact(
          r.periodId,
          includeLaterMonths: r.additionalPeriodIds.isNotEmpty,
        );
      } catch (error, stackTrace) {
        // The request stays decidable without the preview.
        AppLogger.warn('Reopen impact preview failed', tag: 'DuesPeriods', error: error, stackTrace: stackTrace);
      }
    }
    return (virman, disputes, reopens, impacts);
  }

  Future<void> _rejectReopen(PeriodReopenRequest request) async {
    final note = await showSpTextPrompt(
      context: context,
      title: 'Yeniden açma talebini reddet',
      label: 'Ret gerekçesi',
      message: 'Gerekçe, talebi gönderen kişiye gösterilir.',
      submitLabel: 'Reddet',
    );
    if (note == null || !mounted) return;
    await _run(
      () => _repo.decideBillingPeriodReopen(request.id, false, note: note),
      'Talep reddedildi.',
    );
  }

  String _requesterLabel(PeriodReopenRequest r) {
    final name = r.requestedByName ?? accessActorLabel(r.requestedBy);
    final role = r.requestedByRole;
    return role == null ? name : '$name (${auditEnumLabel(role)})';
  }

  Future<void> _approveReopen(PeriodReopenRequest request) async {
    final confirmed = await confirmReopenApproval(context, request);
    if (!confirmed || !mounted) return;
    await _run(
      () async {
        await _repo.decideBillingPeriodReopen(request.id, true);
        BillingPeriodCloseController.periodsRevision.value++;
      },
      'Dönem yeniden açıldı.',
      // Only a sole manager's own request is a single-person approval (#1839).
      stepUpReason: _manage && request.requestedByCaller
          ? 'Tek yönetici onayı için şifrenizi doğrulayın.'
          : 'Yeniden açma onayı için şifrenizi doğrulayın.',
    );
  }

  Widget _requests(BuildContext context, _RequestsData data) {
    final (virman, disputes, allReopens, impacts) = data;
    final reopens = allReopens.where((r) => r.isPending).toList();
    final decided = allReopens.where((r) => !r.isPending).toList().reversed.take(10).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The second approver of these requests needs FinanceManage.
        if (_manage) ...[
          _heading(context, 'İkinci onay bekleyen devir talepleri'),
          financeActions([
            financeAction('finance_seller_pays_queue', 'Satıcı öder talepleri', () =>
              SellerPaysOverrideQueuePage.open(this.context)),
            financeAction('finance_advance_exit_queue', 'Çıkış avans talepleri', () =>
              AdvanceExitSettlementQueuePage.open(this.context)),
          ]),
        ],
        _heading(context, 'Dönem yeniden açma talepleri'),
        if (reopens.isEmpty) _empty(context, 'Bekleyen yeniden açma talebi yok.'),
        for (final r in reopens)
          FinanceHubRow(
            id: 'reopen_request_${r.id}',
            title: 'Dönem ${r.periodName ?? r.periodId} · ${_requesterLabel(r)}',
            subtitle: [
              r.reason,
              if (impacts[r.id] case final impact?) reopenImpactSummary(impact),
            ].join('\n'),
            badge: SpStatusBadge(
              label: recordStatusLabel(r.status),
              tone: _tone(r.status),
            ),
            actions: [
              if (r.isPending && r.requestedByCaller && _manage)
                FinanceHubAction('reopen_withdraw_${r.id}', 'Geri çek', () => _run(() => _repo.withdrawBillingPeriodReopen(r.id), 'Talep geri çekildi.')),
              if (r.isPending && r.callerCanDecide) ...[
                FinanceHubAction('reopen_approve_${r.id}', 'Onayla', () => _approveReopen(r)),
                FinanceHubAction('reopen_reject_${r.id}', 'Reddet', () => _rejectReopen(r)),
              ],
            ],
          ),
        if (decided.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          _heading(context, 'Karara bağlanan yeniden açma talepleri'),
          for (final r in decided)
            FinanceHubRow(
              id: 'reopen_decided_${r.id}',
              title: 'Dönem ${r.periodName ?? r.periodId} · ${_requesterLabel(r)}',
              subtitle: [
                r.reason,
                if (r.decidedBy != null) 'Karar: ${accessActorLabel(r.decidedBy!)}',
                if (r.decisionNote != null) 'Karar notu: ${r.decisionNote}',
              ].join('\n'),
              badge: SpStatusBadge(label: recordStatusLabel(r.status), tone: _tone(r.status)),
            ),
        ],
        if (_manage) ...[
        const SizedBox(height: AppSpacing.lg),
        _heading(context, 'Talep / arıza bildirimleri'),
        const IssueReportList(),
        const SizedBox(height: AppSpacing.lg),
        _heading(context, 'Virman talepleri'),
        if (virman.isEmpty) _empty(context, 'Virman talebi yok.'),
        VirmanRequestRows(
          requests: virman,
          toneOf: _tone,
          onDecide: (id, approve, reason) => _run(
            () => _repo.decideVirman(id, approve, note: reason),
            approve ? 'Virman yapıldı.' : 'Talep reddedildi.',
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _heading(context, 'İtirazlar'),
        if (disputes.isEmpty) _empty(context, 'İtiraz yok.'),
        for (final d in disputes)
          FinanceHubRow(
            id: 'dispute_${d.id}',
            title: 'Daire ${d.unitId} · borç #${d.dueId}',
            subtitle: d.resolutionNote ?? d.reason,
            badge: SpStatusBadge(label: recordStatusLabel(d.status), tone: _tone(d.status)),
            actions: [
              if (d.status == 'OPEN') ...[
                for (final accept in [true, false])
                  FinanceHubAction('dispute_${accept ? 'accept' : 'reject'}_${d.id}', accept ? 'Kabul et' : 'Reddet', () async {
                    final note = await showSpTextPrompt(context: context, title: 'İtirazı sonuçlandır', label: 'Açıklama');
                    if (note != null) await _run(() => _repo.resolveDispute(d.id, accept, note), 'İtiraz sonuçlandı.');
                  }),
              ],
            ],
          ),
        ],
      ],
    );
  }

  // ---- decisions, analytics, KVKK ------------------------------------------

  Widget _decisions(BuildContext context, List<DecisionItem> rows) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_manage) ...[
          financeActions([
            financeAction('finance_decision_add', 'Toplantı oluştur ve karar ekle', () async {
              await showMeetings(this.context, RepositoryRegistry.financeOperations());
              if (mounted) _refresh();
            }),
          ]),
          const SizedBox(height: AppSpacing.md),
        ],
        _decisionRows(rows),
      ],
    );
  }

  Widget _decisionRows(List<DecisionItem> rows) {
    if (rows.isEmpty) {
      return SpGuidanceCard(icon: Icons.gavel_outlined, title: 'Karar defteri boş', message: 'Genel kurul kararları numaralı olarak burada tutulur; bütçeye bağlı karar işletme projesini onaylar; mali yıl sonu tabloları (KMK 35, yedek akçe) da burada karara bağlanır.${_manage ? '' : ' $managerAddsRecords'}');
    }
    return Column(children: [
      for (final d in rows)
        FinanceHubRow(
          id: 'decision_${d.number}',
          title: 'Karar ${d.number}: ${d.title}',
          subtitle: '${d.decidedOn == null ? '' : DateFormat('dd.MM.yyyy').format(d.decidedOn!)} · kabul ${d.yes} / ret ${d.no}',
          badge: SpStatusBadge(label: recordStatusLabel(d.outcome), tone: d.outcome == 'ACCEPTED' ? SpTone.success : SpTone.danger),
        ),
    ]);
  }

  Widget _analytics(BuildContext context, CollectionAnalyticsData a) {
    const pct = trPercent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: AppSpacing.xl, runSpacing: AppSpacing.md, children: [
          SpMetricValue(label: 'Son 3 ay tahsilat', value: pct(a.trailingRate)),
          SpMetricValue(label: 'Dijital ödeme payı', value: pct(a.digitalShare)),
          SpMetricValue(label: 'Elle eşleştirmesiz', value: pct(a.zeroTouchShare)),
        ]),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Dijital ödeme payı: sanal IBAN, kart ve online ödemeler. Elle eşleştirmesiz: kimsenin elle eşleştirmesi gerekmeden borca işlenen tahsilatın payı. Banka ekstresi satırları onayla eşleştirildiği için ikisine de dahil değildir.',
          style: TextStyle(color: AppColors.textSecondary(context), fontSize: SpFontSize.caption),
        ),
        if (a.channels.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          _heading(context, 'Ödeme kanalları'),
          for (final c in a.channels)
            testId('channel_${c.channel}', Text(
              '${PaymentChannel.fromCode(c.channel).label} · ${formatTry(c.amount)} (${pct(c.share)})',
              style: TextStyle(color: AppColors.textPrimary(context), fontSize: SpFontSize.body),
            )),
        ],
        const SizedBox(height: AppSpacing.lg),
        _heading(context, 'Aylık tahsilat'),
        for (final m in a.months)
          testId('kpi_${m.month}', MoneyBreakdownCard(
            title: trMonthLabel(m.month),
            amountLabel: 'Tahakkuk',
            amount: formatTry(m.principalDue),
            values: [
              ('Tahsilat oranı', pct(m.collectionRate)),
              ('Vadesinde tahsilat', pct(m.onTimeRate)),
              ('DSO (gün)', m.dsoDays?.toStringAsFixed(1).replaceAll('.', ',') ?? '—'),
            ],
          )),
        const SizedBox(height: AppSpacing.lg),
        _heading(context, 'Riskli daireler'),
        if (a.atRisk.isEmpty) _empty(context, 'Riskli daire yok.'),
        for (final r in a.atRisk)
          FinanceHubRow(
            id: 'risk_${r.unitLabel}',
            title: r.unitLabel,
            subtitle: 'Skor ${r.score}',
            amount: r.overdue,
            onTap: r.unitId.isEmpty
                ? null
                : () => openUnitJournal(context, repository: _repo, unitId: r.unitId, unitLabel: r.unitLabel),
            badge: SpStatusBadge(label: riskTierLabel(r.tier), tone: r.tier == 'HIGH' ? SpTone.danger : r.tier == 'MEDIUM' ? SpTone.warning : SpTone.neutral),
          ),
      ],
    );
  }

  Widget _kvkk(BuildContext context, List<AccessLogItem> rows) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_manage) testId('kvkk_publish_notice', OutlinedButton.icon(
          key: const Key('kvkk_publish_notice'),
          icon: const Icon(Icons.policy_outlined),
          label: const Text('Aydınlatma metni yayınla'),
          onPressed: () async {
            final body = await showSpTextPrompt(
              context: context,
              title: 'Aydınlatma metni',
              label: 'Metin',
              message: 'Yeni sürüm yayınlanınca sakinler uygulamada onaylar (KVKK 10).',
              minLength: 20,
              maxLines: 10,
            );
            if (body != null) await _run(() => _repo.publishPrivacyNotice('Aydınlatma Metni', body), 'Yayınlandı.');
          },
        )),
        const SizedBox(height: AppSpacing.lg),
        if (_manage) RetentionWorkflowButton(repository: _repo),
        _heading(context, 'Finansal veri erişim kaydı'),
        if (rows.isEmpty) _empty(context, 'Kayıt yok.'),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Text(
              '${r.at == null ? '' : DateFormat('dd.MM.yyyy HH:mm').format(r.at!.toLocal())} · ${accessActionLabel(r.action)} · ${accessResourceLabel(r.resource)} · ${accessActorLabel(r.actor)}',
              style: TextStyle(color: AppColors.textSecondary(context), fontSize: SpFontSize.caption),
            ),
          ),
      ],
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Text(text, style: TextStyle(color: AppColors.textPrimary(context), fontSize: SpFontSize.title, fontWeight: FontWeight.w700)),
      );

  Widget _empty(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Text(text, style: TextStyle(color: AppColors.textSecondary(context), fontSize: SpFontSize.body)),
      );

  Future<void> _showEvidenceGuidance(BuildContext context, CaseItem c) =>
      showEvidenceGuidancePage(context, c);

  SpTone _caseTone(String status) => switch (status) {
        'COLLECTED' => SpTone.success,
        'WRITTEN_OFF' => SpTone.neutral,
        'LAWYER_ASSIGNED' || 'ICRA_FILED' => SpTone.danger,
        'REMINDED' || 'NOTICE_SENT' || 'MEDIATION' => SpTone.warning,
        _ => SpTone.neutral,
      };

  SpTone _planTone(String status) => switch (status) {
        'COMPLETED' => SpTone.success,
        'ACTIVE' => SpTone.info,
        'BROKEN' || 'CANCELLED' => SpTone.danger,
        'PENDING' || 'PENDING_APPROVAL' => SpTone.warning,
        _ => SpTone.neutral,
      };

  SpTone _installmentTone(String status) => switch (status) {
        'PAID' => SpTone.success,
        'PARTIAL' => SpTone.warning,
        'OVERDUE' => SpTone.danger,
        'DUE' => SpTone.neutral,
        _ => SpTone.neutral,
      };

  SpTone _tone(String status) => switch (status) {
        'APPROVED' || 'PAID' || 'COMPLETED' || 'ACCEPTED' => SpTone.success,
        'REJECTED' || 'BROKEN' || 'CANCELLED' => SpTone.danger,
        'PENDING' || 'PENDING_APPROVAL' || 'OPEN' || 'PARTIALLY_PAID' || 'ACTIVE' => SpTone.warning,
        _ => SpTone.neutral,
      };
}
