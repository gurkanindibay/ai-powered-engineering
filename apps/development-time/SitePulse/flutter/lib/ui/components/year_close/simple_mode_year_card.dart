import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../dues/billing_period_close_controller.dart';
import '../dues/dues_year_header.dart';
import 'fiscal_year_page.dart';

/// The current fiscal year with its 12-month strip. It is the simple-mode
/// manager's main screen entry; standard mode keeps only the status strip and
/// the way to period management (#1562).
class SimpleModeYearCard extends StatefulWidget {
  const SimpleModeYearCard({
    super.key,
    this.repository,
    this.fiscalYears,
    this.periods = const [],
    this.onManagePeriods,
  });

  final PaymentsPhase3Repository? repository;
  final FiscalYearRepository? fiscalYears;

  /// The site's months; the strip is read again when one of them changes.
  final List<DuesPeriodItem> periods;
  final VoidCallback? onManagePeriods;

  @override
  State<SimpleModeYearCard> createState() => _SimpleModeYearCardState();
}

class _SimpleModeYearCardState extends State<SimpleModeYearCard> {
  late final BillingPeriodCloseController _controller =
      BillingPeriodCloseController(repository: widget.repository);
  FiscalYearOverview? _year;
  SiteModeStatus? _mode;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    BillingPeriodCloseController.siteModeRevision.addListener(_reload);
    _reload();
  }

  static String _signature(List<DuesPeriodItem> periods) => [
    for (final period in periods)
      '${period.siteId}:${period.id}:${period.status}',
  ].join(',');

  @override
  void didUpdateWidget(covariant SimpleModeYearCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_signature(oldWidget.periods) != _signature(widget.periods)) _reload();
  }

  @override
  void dispose() {
    BillingPeriodCloseController.siteModeRevision.removeListener(_reload);
    _controller.dispose();
    super.dispose();
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    final generation = ++_generation;
    final mode = await _controller.loadSiteMode();
    final year = await _currentYear();
    if (!mounted || generation != _generation) return;
    setState(() {
      _mode = mode;
      _year = year;
    });
  }

  Future<FiscalYearOverview?> _currentYear() async {
    try {
      final repository = widget.fiscalYears ?? RepositoryRegistry.fiscalYears();
      // Newest first; the timeline includes the running year.
      return (await repository.fiscalYearTimeline()).firstOrNull;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Fiscal years request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final year = _year;
    if (year == null) return const SizedBox.shrink();
    final simple = _mode?.isSimple ?? false;
    final id = simple ? 'cockpit_year_card' : 'cockpit_year_strip';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: testId(
            id,
            Column(
              key: Key(id),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DuesYearHeader(
                  year: year,
                  accountantCloses: _mode?.hasAccountant ?? false,
                ),
                const SizedBox(height: AppSpacing.xs),
                if (simple) FiscalYearPage.entryButton(context),
                if (widget.onManagePeriods != null)
                  testId(
                    'cockpit_manage_periods',
                    TextButton(
                      key: const Key('cockpit_manage_periods'),
                      onPressed: widget.onManagePeriods,
                      child: const Text(AppStrings.managePeriods),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
