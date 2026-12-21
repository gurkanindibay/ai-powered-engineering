import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/models/accountant_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../testing/test_id.dart';
import '../../payments/finance_hub_page.dart';
import '../app_fullscreen_page.dart';
import '../dues/close_month_card.dart';
import '../dues/dues_close_wizard.dart';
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
  });

  final AccountantBoardRow site;
  final AccountantRepository repository;
  final PaymentsPhase3Repository? periodRepository;

  @override
  State<AccountantSitePage> createState() => _AccountantSitePageState();
}

class _AccountantSitePageState extends State<AccountantSitePage> {
  List<DuesPeriodItem> _periods = const [];
  bool _loading = true;
  bool _failed = false;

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
        _loading = false;
        _failed = false;
      });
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

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: widget.site.siteName,
    subtitle: 'Ay ve yıl kapanışı',
    maxWidth: 960,
    actions: [
      FiscalYearPage.entryButton(
        context,
        role: UserRole.accountant,
        canRecordAssemblyDecision: false,
      ),
      testId(
        'accountant_finance_hub',
        IconButton(
          key: const Key('accountant_finance_hub'),
          tooltip: 'Finans Masası',
          icon: const Icon(Icons.account_balance_outlined),
          onPressed: () => AppFullscreenPage.push<void>(
            context: context,
            builder: (_) => FinanceHubPage(
              siteName: widget.site.siteName,
              repository: widget.periodRepository,
              initialSection: FinanceSection.collections,
              accountant: true,
            ),
          ),
        ),
      ),
    ],
    child: _body(),
  );

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return Column(
        children: [
          const Text('Dönemler yüklenemedi.'),
          TextButton(onPressed: _load, child: const Text('Tekrar dene')),
        ],
      );
    }
    if (_periods.isEmpty) return const Text('Bu sitede henüz dönem yok.');
    final newestFirst = [..._periods]
      ..sort((a, b) {
        final dateOrder = b.dueDate.compareTo(a.dueDate);
        return dateOrder != 0 ? dateOrder : a.id.compareTo(b.id);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final period in newestFirst)
              SpStatusBadge(
                label:
                    '${period.periodName} · ${monthStateLabel(period.status)}',
                tone: period.status == 'CLOSED' || period.status == 'LOCKED'
                    ? SpTone.success
                    : SpTone.neutral,
              ),
          ],
        ),
      ],
    );
  }
}
