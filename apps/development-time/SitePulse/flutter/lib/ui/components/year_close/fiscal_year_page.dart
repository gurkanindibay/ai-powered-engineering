import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../app_fullscreen_page.dart';
import 'year_close_labels.dart';
import 'year_close_wizard.dart';

/// Year page (UX-9): the month strip, the year state, YC1–YC6 and the
/// year-end figures once the year is closed.
class FiscalYearPage extends StatefulWidget {
  const FiscalYearPage({super.key, this.repository, this.periods});

  final FiscalYearRepository? repository;
  final PaymentsPhase3Repository? periods;

  /// The "Mali yıl" action of the billing periods page.
  static Widget entryButton(BuildContext context) => testId(
    'fiscal_year_open',
    TextButton(
      key: const Key('fiscal_year_open'),
      onPressed: () => AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => const FiscalYearPage(),
      ),
      child: const Text('Mali yıl'),
    ),
  );

  @override
  State<FiscalYearPage> createState() => _FiscalYearPageState();
}

class _FiscalYearPageState extends State<FiscalYearPage> {
  late final FiscalYearRepository _repository;
  late final PaymentsPhase3Repository _periods;
  List<FiscalYearOverview> _years = const [];
  int? _selected;
  CloseEvaluation? _checks;
  FiscalYearSnapshot? _snapshot;
  bool _loading = true;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? RepositoryRegistry.fiscalYears();
    _periods = widget.periods ?? RepositoryRegistry.paymentsPhase3();
    _load();
  }

  Future<void> _load([int? year]) async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final years = await _repository.fiscalYears();
      final selected = year ?? _selected ?? years.firstOrNull?.year;
      final current = years.where((item) => item.year == selected).firstOrNull;
      final checks = current == null || !current.isClosing
          ? null
          : await _repository.yearCloseChecks(current.year);
      final snapshot = current?.snapshotVersion == null
          ? null
          : await _repository.fiscalYearSnapshot(current!.year);
      if (!mounted || generation != _generation) return;
      setState(() {
        _years = years;
        _selected = selected;
        _checks = checks;
        _snapshot = snapshot;
        _loading = false;
      });
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Fiscal year page request failed',
        tag: 'YearClose',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _startClose(int year) async {
    await AppFullscreenPage.push<bool>(
      context: context,
      builder: (_) => YearCloseWizard(
        year: year,
        repository: _repository,
        periods: _periods,
      ),
    );
    if (mounted) await _load(year);
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Mali yıl',
    subtitle: 'Yıl durumu ve yıl sonu kapanışı',
    maxWidth: 960,
    child: _body(context),
  );

  Widget _body(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return Column(
        children: [
          const Text('Mali yıl bilgileri yüklenemedi.'),
          TextButton(onPressed: _load, child: const Text('Tekrar dene')),
        ],
      );
    }
    final year = _years.where((item) => item.year == _selected).firstOrNull;
    if (year == null) {
      return const Text('İlk mali yıl sona erdiğinde burada görünecek.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_years.length > 1)
          Wrap(
            spacing: 8,
            children: [
              for (final item in _years)
                ChoiceChip(
                  label: Text('${item.year}'),
                  selected: item.year == year.year,
                  onSelected: (_) => _load(item.year),
                ),
            ],
          ),
        const SizedBox(height: 12),
        testId(
          'fiscal_year_state',
          SpStatusBadge(
            label: '${year.year} · ${fiscalYearStateLabel(year.state)}',
            tone: year.isClosing ? SpTone.warning : SpTone.info,
          ),
        ),
        const SizedBox(height: 8),
        Text('${year.closedMonthCount}/${year.months.length} ay kapalı'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final month in year.months)
              SpStatusBadge(
                label:
                    '${month.periodKey} · ${monthStateLabel(month.status)}'
                    '${month.reviewStatus == 'REVIEWED' ? ' · incelendi' : ''}',
                tone: month.isClosed ? SpTone.success : SpTone.neutral,
              ),
          ],
        ),
        if (_checks != null) ...[
          const SizedBox(height: 24),
          Text('Kontroller', style: Theme.of(context).textTheme.titleMedium),
          for (final check in _checks!.checks)
            Text(
              '${check.checkId} · '
              '${check.isBlocked
                  ? 'Engel'
                  : check.needsReason
                  ? 'Uyarı'
                  : 'Geçti'}: '
              '${yearCheckLabel(check.checkId)}',
            ),
        ],
        if (_snapshot != null) ...[
          const SizedBox(height: 24),
          Text(
            'Yıl sonu özeti · v${_snapshot!.version}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text('Gelir: ${formatTry(_snapshot!.totalIncome)}'),
          Text('Gider: ${formatTry(_snapshot!.totalExpense)}'),
          Text('Yedek akçe: ${formatTry(_snapshot!.reserveBalance)}'),
          Text('Toplam borç: ${formatTry(_snapshot!.totalDebt)}'),
        ],
        if (year.isClosing) ...[
          const SizedBox(height: 24),
          testId(
            'year_close_start',
            FilledButton(
              key: const Key('year_close_start'),
              onPressed: () => _startClose(year.year),
              child: const Text('Yıl sonu kapanışını başlat'),
            ),
          ),
        ],
      ],
    );
  }
}
