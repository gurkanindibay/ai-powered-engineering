import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/accountant_models.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../../design_system/sp_filter_chip.dart';
import '../../navigation/sub_view.dart';
import '../../payments/finance_hub_page.dart';
import '../../features/finance_operations/site_finance_workflows.dart';
import '../../payments/finance_approval_queue_actions.dart';
import '../app_fullscreen_page.dart';
import 'accountant_contacts_page.dart';
import 'accountant_flat_statements_page.dart';
import '../dues/auto_close_attention_card.dart';
import '../dues/billing_period_close_controller.dart';
import '../dues/close_month_card.dart';
import '../dues/closed_period_page.dart';
import '../dues/dues_close_wizard.dart';
import '../dues/month_check_labels.dart';
import '../dues/reopen_status_widgets.dart';
import '../year_close/fiscal_year_page.dart';
import '../year_close/year_close_labels.dart';

/// One assigned site of the accountant: its months, the month close wizard and
/// the year page. The session must already be switched to this site.
class AccountantSitePage extends StatefulWidget {
  const AccountantSitePage({
    super.key,
    required this.site,
    required this.repository,
    this.periodRepository,
    this.residentsRepository,
    this.paymentsRepository,
  });

  final AccountantBoardRow site;
  final AccountantRepository repository;
  final PaymentsPhase3Repository? periodRepository;
  final ResidentsRepository? residentsRepository;
  final PaymentsRepository? paymentsRepository;

  @override
  State<AccountantSitePage> createState() => _AccountantSitePageState();
}

class _AccountantSitePageState extends State<AccountantSitePage> {
  List<DuesPeriodItem> _periods = const [];
  bool _loading = true;
  bool _failed = false;
  String? _selectedId;
  late final Future<List<ReconciliationQueueItem>> _bankLines =
      (widget.paymentsRepository ?? RepositoryRegistry.payments())
          .openBankLines();
  final _checks = <String, Future<CloseEvaluation?>>{};
  late final _closeController = BillingPeriodCloseController(
    repository: widget.periodRepository,
  );
  AutoCloseAttention? _attention;
  String? _attentionRetryDate;
  String? _attentionCheck;

  DuesPeriodItem? get _oldestOpen =>
      DuesPeriodLifecycle(_periods).chronological
          .where(
            (period) =>
                period.periodStatus == DuesPeriodStatus.active ||
                period.periodStatus == DuesPeriodStatus.reopened,
          )
          .firstOrNull;

  /// Why the automatic close did not run (#1718).
  Future<void> _loadAttention() async {
    final mode = await _closeController.loadSiteMode();
    final attention = mode?.autoCloseAttention;
    final period = _oldestOpen;
    CloseEvaluation? evaluation;
    if (attention == AutoCloseAttention.reviewChecks && period != null) {
      evaluation = await _closeController.evaluateClose(period.id);
    }
    if (!mounted) return;
    final blocked = evaluation?.checks.where((c) => c.isBlocked).firstOrNull;
    setState(() {
      _attention = attention;
      _attentionRetryDate = mode?.autoCloseRetryDate;
      _attentionCheck = blocked == null
          ? null
          : monthCheckWording(blocked.checkId).$2;
    });
  }

  @override
  void dispose() {
    _closeController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final periods = await widget.repository.periods(widget.site.siteId);
      if (!mounted) return;
      setState(() {
        _periods = periods;
        _checks.clear();
        _loading = false;
        _failed = false;
      });
      await _loadAttention();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accountant site periods request failed',
        tag: 'AccountantBoard',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  /// The actions move between the app bar and the body with the width; the
  /// keys keep their open pages from being opened a second time (#2090).
  final _yearKey = GlobalKey();
  final _financeKey = GlobalKey();

  List<Widget> _actions(BuildContext context) => [
    SubViewPage(
      key: _yearKey,
      path: 'sites/${widget.site.siteId}/year',
      fallback: 'sites/${widget.site.siteId}',
      open: () => AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => const FiscalYearPage(
          role: UserRole.accountant,
          canRecordAssemblyDecision: false,
        ),
      ),
      builder: (context, open) => testId(
        'fiscal_year_open',
        TextButton(
          key: const Key('fiscal_year_open'),
          onPressed: open,
          child: const Text('Mali yıl'),
        ),
      ),
    ),
    SubViewPage(
      key: _financeKey,
      path: 'sites/${widget.site.siteId}/finance',
      fallback: 'sites/${widget.site.siteId}',
      open: _openFinanceDesk,
      builder: (context, open) => testId(
        'accountant_finance_hub',
        TextButton.icon(
          key: const Key('accountant_finance_hub'),
          icon: const Icon(Icons.account_balance_outlined),
          label: const Text('Finans Masası'),
          onPressed: open,
        ),
      ),
    ),
  ];

  List<Widget> _bodyActions(BuildContext context) => [
    testId(
      'accountant_heating',
      TextButton.icon(
        key: const Key('accountant_heating'),
        icon: const Icon(Icons.thermostat_outlined),
        label: const Text('Isınma gideri'),
        onPressed: () => showHeatPeriods(
          context,
          RepositoryRegistry.financeOperations(),
          readOnly: true,
        ),
      ),
    ),
    testId(
      'accountant_flat_statements',
      TextButton.icon(
        key: const Key('accountant_flat_statements'),
        icon: const Icon(Icons.receipt_long_outlined),
        label: const Text('Daire ekstreleri'),
        onPressed: () => AppFullscreenPage.push<void>(
          context: context,
          builder: (_) => AccountantFlatStatementsPage(
            siteId: widget.site.siteId,
            siteName: widget.site.siteName,
            repository:
                widget.residentsRepository ?? RepositoryRegistry.residents(),
          ),
        ),
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final narrow =
        MediaQuery.sizeOf(context).width < AppBreakpoints.compactList;
    return AppFullscreenPage(
      title: widget.site.siteName,
      subtitle: 'Ay ve yıl kapanışı',
      maxWidth: 960,
      actions: narrow ? null : _actions(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Narrow screens keep the app bar for the site name (#1719).
          if (narrow)
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: _actions(context),
            ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: _bodyActions(context),
          ),
          SubViewPage(
            path: 'sites/${widget.site.siteId}/contacts',
            fallback: 'sites/${widget.site.siteId}',
            open: () => AppFullscreenPage.push<void>(
              context: context,
              builder: (_) => AccountantContactsPage(
                siteId: widget.site.siteId,
                siteName: widget.site.siteName,
                repository:
                    widget.residentsRepository ??
                    RepositoryRegistry.residents(),
              ),
            ),
            builder: (context, open) => testId(
              'accountant_contacts',
              TextButton.icon(
                key: const Key('accountant_contacts'),
                icon: const Icon(Icons.group_outlined),
                label: const Text('Malikler ve sakinler'),
                onPressed: open,
              ),
            ),
          ),
          FinanceApprovalQueueActions(
            accountant: true,
            showHeading: true,
            hideWhenEmpty: true,
            onOpenCorrections: () => AppFullscreenPage.push<void>(
              context: context,
              builder: (_) => FinanceHubPage(
                siteName: widget.site.siteName,
                repository: widget.periodRepository,
                initialSection: FinanceSection.corrections,
                accountant: true,
                siteId: widget.site.siteId,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          _body(),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return Column(
        children: [
          const Text('Dönemler yüklenemedi.'),
          TextButton(
            onPressed: _load,
            child: const Text(AppStrings.retryAction),
          ),
        ],
      );
    }
    if (_periods.isEmpty) return const Text('Bu sitede henüz dönem yok.');
    final newestFirst = [..._periods]
      ..sort((a, b) {
        final dateOrder = b.dueDate.compareTo(a.dueDate);
        return dateOrder != 0 ? dateOrder : a.id.compareTo(b.id);
      });
    final selected = newestFirst.firstWhere(
      (period) => period.id == _selectedId,
      // The month to close next, not a month that cannot be closed yet.
      orElse: () => _oldestOpen ?? newestFirst.first,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if ((_attention, _oldestOpen) case (final attention?, final open?))
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: AutoCloseAttentionCard(
              attention: attention,
              period: open,
              retryDate: _attentionRetryDate,
              check: _attentionCheck,
              closeInFlight: false,
              viewerIsAccountant: true,
            ),
          ),
        CloseMonthCard(
          periods: _periods,
          repository: widget.periodRepository,
          viewerIsAccountant: true,
          host: CloseWizardHost(
            loadSummary: widget.repository.periodSummary,
            loadPeriods: _load,
            loadOverview: () async {},
          ),
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final period in newestFirst)
              SpFilterChip(
                id: 'accountant_period_${period.id}',
                label:
                    '${period.periodName} · ${monthStateLabel(period.status)}',
                selected: period.id == selected.id,
                onSelected: () => setState(() => _selectedId = period.id),
              ),
          ],
        ),
        const SizedBox(height: 16),
        _details(selected),
      ],
    );
  }

  /// Names the waiting bank lines and who has to act on them.
  Widget _bankLinesBlocker(String checkId) => FutureBuilder(
    future: _bankLines,
    builder: (context, snapshot) => testId(
      'accountant_bank_lines_blocker',
      ListTile(
        key: const Key('accountant_bank_lines_blocker'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.error_outline),
        title: Text(monthCheckWording(checkId).$2),
        subtitle: Text(
          [
            'Engel · Site yöneticisi eşleştirir veya reddeder.',
            for (final line
                in snapshot.data ?? const <ReconciliationQueueItem>[])
              '${DateFormat('dd.MM.yyyy').format(line.transaction.date)} · '
                  '${line.transaction.senderName ?? line.transaction.description}'
                  ' · ${formatTry(line.transaction.amount)}',
          ].join('\n'),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: _openFinanceDesk,
      ),
    ),
  );

  Future<void> _closeReopened(DuesPeriodItem period) async {
    await launchCloseWizard(
      context,
      host: CloseWizardHost(
        loadSummary: widget.repository.periodSummary,
        loadPeriods: _load,
        loadOverview: () async {},
      ),
      closeController: _closeController,
      period: period,
    );
    if (mounted) await _load();
  }

  Future<void> _openFinanceDesk() => AppFullscreenPage.push<void>(
    context: context,
    builder: (_) => FinanceHubPage(
      siteName: widget.site.siteName,
      repository: widget.periodRepository,
      initialSection: FinanceSection.collections,
      accountant: true,
      siteId: widget.site.siteId,
    ),
  );

  Widget _details(DuesPeriodItem period) {
    if (period.status == 'CLOSED' || period.status == 'LOCKED') {
      return ClosedPeriodDetails(
        key: ValueKey(period.id),
        period: period,
        accountant: true,
        repository:
            widget.periodRepository ?? RepositoryRegistry.paymentsPhase3(),
      );
    }
    return FutureBuilder<CloseEvaluation?>(
      key: ValueKey(period.id),
      future: _checks[period.id] ??= _closeController.evaluateClose(period.id),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final evaluation = snapshot.data;
        if (evaluation == null) {
          return Column(
            children: [
              const Text(AppStrings.checksLoadFailed),
              TextButton(
                onPressed: () => setState(() {
                  _checks.remove(period.id);
                }),
                child: const Text(AppStrings.retryAction),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (period.periodStatus == DuesPeriodStatus.reopened)
              ReopenedMonthRecord(
                periodId: period.id,
                periodName: period.periodName,
                repository:
                    widget.periodRepository ??
                    RepositoryRegistry.paymentsPhase3(),
                onCloseAgain: () => _closeReopened(period),
              ),
            Text(
              AppStrings.closingChecks,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            // Blocking checks first, then warnings (#1719).
            for (final check in [
              ...evaluation.checks.where((c) => c.isBlocked),
              ...evaluation.checks.where((c) => c.isWarning),
              ...evaluation.checks.where((c) => !c.isBlocked && !c.isWarning),
            ])
              if (check.checkId == 'C2' &&
                  check.isBlocked &&
                  _oldestOpen != null &&
                  _oldestOpen!.id != period.id)
                // The blocker names the month and links to it (#1745).
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.error_outline),
                  title: Text('Önce ${_oldestOpen!.periodName} kapatılmalı.'),
                  subtitle: const Text('Engel'),
                  trailing: testId(
                    'accountant_open_blocking_month',
                    TextButton(
                      onPressed: () =>
                          setState(() => _selectedId = _oldestOpen!.id),
                      child: const Text('Aya git'),
                    ),
                  ),
                )
              else if (check.checkId == 'C5' && check.isBlocked)
                _bankLinesBlocker(check.checkId)
              else
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(switch (check.status) {
                    'BLOCKED' => Icons.error_outline,
                    'WARNING' => Icons.warning_amber_outlined,
                    _ => Icons.check,
                  }),
                  title: Text(
                    check.isBlocked || check.isWarning
                        ? monthCheckWording(check.checkId).$2
                        : monthCheckWording(check.checkId).$1,
                  ),
                  subtitle: Text(switch (check.status) {
                    'BLOCKED' => 'Engel',
                    'WARNING' => 'Uyarı',
                    _ => 'Tamam',
                  }),
                ),
          ],
        );
      },
    );
  }
}
