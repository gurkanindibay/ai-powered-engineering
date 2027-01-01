import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_page_header.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/accountant_models.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../repository_registry.dart';
import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../design_system/sp_feedback.dart';
import '../../navigation/sub_view.dart';
import '../../payments/advance_exit_settlement_queue.dart';
import '../../payments/finance_hub_page.dart';
import '../../payments/payment_reassignment_page.dart';
import '../app_fullscreen_page.dart';
import '../dues/billing_period_close_controller.dart';
import '../dues/dues_close_wizard.dart';
import 'accountant_board_widgets.dart';
import 'accountant_site_page.dart';

export 'accountant_board_widgets.dart' show accountantChecklistLabel;

/// The board's filters (UX-7); [all] shows every assigned site.
enum AccountantBoardFilter {
  all('Tümü'),
  blocked('Engelli'),
  ready('Kapatılabilir'),
  finding('Denetim bulgusu'),
  waitingForAuditor('Denetçi bekliyor'),
  yearEndDue('Yıl sonu');

  const AccountantBoardFilter(this.label);

  final String label;

  bool matches(AccountantBoardRow row) => switch (this) {
    AccountantBoardFilter.all => true,
    AccountantBoardFilter.blocked =>
      row.checklistStatus == AccountantChecklistStatus.blocked,
    AccountantBoardFilter.ready =>
      row.checklistStatus == AccountantChecklistStatus.ready,
    AccountantBoardFilter.finding => row.openFindings.isNotEmpty,
    AccountantBoardFilter.waitingForAuditor => row.waitingForAuditor,
    AccountantBoardFilter.yearEndDue => row.yearEndDue != null,
  };
}

/// The accountant's home: one row per assigned site with filters (UX-7).
class AccountantBoardView extends StatefulWidget {
  const AccountantBoardView({
    super.key,
    this.repository,
    this.periodRepository,
  });

  final AccountantRepository? repository;
  final PaymentsPhase3Repository? periodRepository;

  @override
  State<AccountantBoardView> createState() => _AccountantBoardViewState();
}

class _AccountantBoardViewState extends State<AccountantBoardView> {
  static const _compareFrom = 4;

  late final AccountantRepository _repository =
      widget.repository ?? RepositoryRegistry.accountant();
  List<AccountantBoardRow> _rows = const [];
  AccountantBoardFilter _filter = AccountantBoardFilter.all;
  bool _loading = true;
  bool _failed = false;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await _repository.board();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
        _failed = false;
      });
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accountant board request failed',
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

  Future<void> _open(AccountantBoardRow row) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await _repository.openSite(row.siteId);
      if (!mounted) return;
      // Pushed pages are outside the dashboard's [SubViewScope]; hand it on.
      final view = SubViewScope.maybeOf(context);
      await AppFullscreenPage.push<void>(
        context: context,
        builder: (_) {
          final page = AccountantSitePage(
            site: row,
            repository: _repository,
            periodRepository: widget.periodRepository,
          );
          return view == null ? page : SubViewScope(view: view, child: page);
        },
      );
      if (mounted) await _load();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accountant site switch failed',
        tag: 'AccountantBoard',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      SpToast.error(context, 'Site açılamadı.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SpPageHeader(title: 'Siteler', icon: Icons.apartment_outlined),
      const SizedBox(height: AppSpacing.lg),
      ..._body(),
    ],
  );

  /// Opens a site through its URL, `sites/<id>`, when there is one.
  void _select(AccountantBoardRow row) {
    final view = SubViewScope.maybeOf(context);
    if (view == null) {
      _open(row);
    } else if (!_opening) {
      view.value = 'sites/${row.siteId}';
    }
  }

  Future<void> _openExitSettlements(AccountantBoardRow row) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await _repository.openSite(row.siteId);
      if (!mounted) return;
      await AppFullscreenPage.push<void>(
        context: context,
        builder: (_) =>
            AdvanceExitSettlementQueuePage(repository: widget.periodRepository),
      );
      if (mounted) await _load();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accountant approval queue could not be opened',
        tag: 'AccountantBoard',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) SpToast.error(context, 'Talepler açılamadı.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openCorrections(AccountantBoardRow row) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await _repository.openSite(row.siteId);
      if (!mounted) return;
      await AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => FinanceHubPage(
          siteName: row.siteName,
          repository: widget.periodRepository,
          initialSection: FinanceSection.corrections,
          accountant: true,
          siteId: row.siteId,
        ),
      );
      if (mounted) await _load();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accountant corrections queue could not be opened',
        tag: 'AccountantBoard',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) SpToast.error(context, 'Düzeltme kuyruğu açılamadı.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openReassignments(AccountantBoardRow row) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await _repository.openSite(row.siteId);
      if (!mounted) return;
      await AppFullscreenPage.push<void>(
        context: context,
        builder: (_) =>
            PaymentReassignmentQueuePage(repository: widget.periodRepository),
      );
      if (mounted) await _load();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accountant reassignment queue could not be opened',
        tag: 'AccountantBoard',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) SpToast.error(context, 'Aktarım kuyruğu açılamadı.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _close(AccountantBoardRow row) async {
    if (_opening) return;
    setState(() => _opening = true);
    final controller = BillingPeriodCloseController(
      repository: widget.periodRepository,
    );
    try {
      await _repository.openSite(row.siteId);
      final periods = await _repository.periods(row.siteId);
      final period = periods.where((item) => item.id == row.periodId);
      if (!mounted) return;
      if (period.isEmpty) {
        SpToast.error(context, 'Dönem bulunamadı.');
      } else {
        await launchCloseWizard(
          context,
          host: CloseWizardHost(
            loadSummary: _repository.periodSummary,
            loadPeriods: () async {},
            loadOverview: () async {},
          ),
          closeController: controller,
          period: period.first,
        );
      }
      if (mounted) await _load();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accountant month close could not be started',
        tag: 'AccountantBoard',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      SpToast.error(context, 'Kapatma ekranı açılamadı.');
    } finally {
      controller.dispose();
      if (mounted) setState(() => _opening = false);
    }
  }

  List<Widget> _body() {
    if (_loading) return const [Center(child: CircularProgressIndicator())];
    if (_failed) {
      return [
        const Text('Siteler yüklenemedi.'),
        TextButton(onPressed: _load, child: const Text('Tekrar dene')),
      ];
    }
    final visible = _rows.where(_filter.matches).toList();
    return [
      // Opens the site a deep link or browser navigation names.
      for (final row in _rows)
        SubViewPage(
          key: ValueKey(row.siteId), // testid-lint: ignore
          path: 'sites/${row.siteId}',
          nested: true,
          open: () => _open(row),
          builder: (_, _) => const SizedBox.shrink(),
        ),
      if (_rows.any((row) => row.pendingTotal > 0)) ...[
        testId(
          'accountant_waiting_list',
          Text(
            'Onayınızı bekleyenler (${_rows.fold<int>(0, (sum, row) => sum + row.pendingTotal)})',
            key: const Key('accountant_waiting_list'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final row in _rows) ...[
          if ((row.pendingExitSettlements ?? 0) > 0)
            testId(
              'accountant_pending_exit_${row.siteId}',
              OutlinedButton.icon(
                key: Key('accountant_pending_exit_${row.siteId}'),
                onPressed: _opening ? null : () => _openExitSettlements(row),
                icon: const Icon(Icons.assignment_turned_in_outlined),
                label: Text(
                  '${row.siteName} · ${row.pendingExitSettlements} talep',
                ),
              ),
            ),
          if (row.pendingCorrections > 0)
            testId(
              'accountant_pending_corrections_${row.siteId}',
              OutlinedButton.icon(
                key: Key('accountant_pending_corrections_${row.siteId}'),
                onPressed: _opening ? null : () => _openCorrections(row),
                icon: const Icon(Icons.build_outlined),
                label: Text(
                  '${row.siteName} · ${row.pendingCorrections} düzeltme',
                ),
              ),
            ),
          if (row.pendingPaymentReassignments > 0)
            testId(
              'accountant_pending_reassignments_${row.siteId}',
              OutlinedButton.icon(
                key: Key('accountant_pending_reassignments_${row.siteId}'),
                onPressed: _opening ? null : () => _openReassignments(row),
                icon: const Icon(Icons.swap_horiz),
                label: Text(
                  '${row.siteName} · ${row.pendingPaymentReassignments} aktarım',
                ),
              ),
            ),
        ],
        const SizedBox(height: AppSpacing.lg),
      ],
      AccountantBoardSummary(rows: _rows),
      const SizedBox(height: AppSpacing.lg),
      Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          for (final filter in AccountantBoardFilter.values)
            testId(
              'accountant_filter_${filter.name}',
              Semantics(
                label:
                    '${filter.label} (${_rows.where(filter.matches).length})',
                inMutuallyExclusiveGroup: true,
                checked: _filter == filter,
                onTap: _filter == filter || _rows.any(filter.matches)
                    ? () => setState(() => _filter = filter)
                    : null,
                child: ExcludeSemantics(
                  child: ChoiceChip(
                    key: Key('accountant_filter_${filter.name}'),
                    label: Text(
                      '${filter.label} (${_rows.where(filter.matches).length})',
                    ),
                    selected: _filter == filter,
                    onSelected: _filter == filter || _rows.any(filter.matches)
                        ? (_) => setState(() => _filter = filter)
                        : null,
                  ),
                ),
              ),
              onTap: _filter == filter || _rows.any(filter.matches)
                  ? () => setState(() => _filter = filter)
                  : null,
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
      if (visible.isEmpty)
        SpGuidanceCard(
          icon: Icons.filter_alt_off_outlined,
          title: 'Bu filtrede site yok.',
          message: _filter == AccountantBoardFilter.all
              ? AppStrings.accountantBoardNoSites
              : AppStrings.accountantBoardClearFilter,
          tone: SpTone.neutral,
          action: _filter == AccountantBoardFilter.all
              ? null
              : TextButton(
                  onPressed: () =>
                      setState(() => _filter = AccountantBoardFilter.all),
                  child: const Text(AppStrings.showAll),
                ),
        ),
      if (visible.isNotEmpty)
        AccountantBoardSites(
          rows: visible,
          // Many sites are compared in a table where the width allows it.
          compare: _rows.length >= _compareFrom,
          onOpen: _opening ? null : _select,
          onClose: _opening ? null : _close,
        ),
    ];
  }
}
