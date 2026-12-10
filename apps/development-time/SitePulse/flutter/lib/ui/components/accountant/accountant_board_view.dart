import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_page_header.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/accountant_models.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../../design_system/sp_feedback.dart';
import '../app_fullscreen_page.dart';
import 'accountant_site_page.dart';

/// The board's filters (UX-7); [all] shows every assigned site.
enum AccountantBoardFilter {
  all('Tümü'),
  blocked('Engelli'),
  ready('Kapatılabilir'),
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
    AccountantBoardFilter.waitingForAuditor => row.waitingForAuditor,
    AccountantBoardFilter.yearEndDue => row.yearEndDue != null,
  };
}

String accountantChecklistLabel(AccountantBoardRow row) =>
    switch (row.checklistStatus) {
      AccountantChecklistStatus.blocked =>
        '${row.periodName} · ${row.blockedChecks.length} kontrol engelliyor',
      AccountantChecklistStatus.ready =>
        row.warningCount == 0
            ? '${row.periodName} · kapatılabilir'
            : '${row.periodName} · kapatılabilir, ${row.warningCount} uyarı',
      AccountantChecklistStatus.inProgress => '${row.periodName} · ay sürüyor',
      AccountantChecklistStatus.upToDate => 'Açık ay yok',
    };

String _day(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}.'
    '${date.month.toString().padLeft(2, '0')}.${date.year}';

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
      await AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => AccountantSitePage(
          site: row,
          repository: _repository,
          periodRepository: widget.periodRepository,
        ),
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
      Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          for (final filter in AccountantBoardFilter.values)
            testId(
              'accountant_filter_${filter.name}',
              ChoiceChip(
                key: Key('accountant_filter_${filter.name}'),
                label: Text(
                  '${filter.label} (${_rows.where(filter.matches).length})',
                ),
                selected: _filter == filter,
                onSelected: (_) => setState(() => _filter = filter),
              ),
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
      if (visible.isEmpty) const Text('Bu filtrede site yok.'),
      for (final row in visible) _card(row),
    ];
  }

  Widget _card(AccountantBoardRow row) => Card(
    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(row.siteName, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          testId(
            'accountant_status_${row.siteId}',
            Text(accountantChecklistLabel(row)),
            label: accountantChecklistLabel(row),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (row.daysOverdue > 0)
                SpStatusBadge(
                  label: '${row.daysOverdue} gün gecikti',
                  tone: SpTone.warning,
                ),
              if (row.autoCloseDate != null)
                SpStatusBadge(
                  label: 'Otomatik kapanış ${_day(row.autoCloseDate!)}',
                ),
              if (row.waitingForAuditor)
                const SpStatusBadge(
                  label: 'Denetçi bekliyor',
                  tone: SpTone.neutral,
                ),
              if (row.yearEndDue != null)
                SpStatusBadge(
                  label: '${row.yearEndDue} yıl sonu bekliyor',
                  tone: SpTone.warning,
                ),
              testId(
                'accountant_open_${row.siteId}',
                TextButton(
                  key: Key('accountant_open_${row.siteId}'),
                  onPressed: _opening ? null : () => _open(row),
                  child: const Text('Siteyi aç'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
