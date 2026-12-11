import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../dues/billing_period_close_controller.dart';
import '../dues/dues_year_header.dart';
import 'fiscal_year_page.dart';

/// The simple-mode manager's main screen entry: the current fiscal year with
/// its 12-month strip. Standard mode shows nothing here.
class SimpleModeYearCard extends StatefulWidget {
  const SimpleModeYearCard({super.key, this.repository, this.fiscalYears});

  final PaymentsPhase3Repository? repository;
  final FiscalYearRepository? fiscalYears;

  @override
  State<SimpleModeYearCard> createState() => _SimpleModeYearCardState();
}

class _SimpleModeYearCardState extends State<SimpleModeYearCard> {
  late final BillingPeriodCloseController _controller =
      BillingPeriodCloseController(repository: widget.repository);
  FiscalYearOverview? _year;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    BillingPeriodCloseController.siteModeRevision.addListener(_reload);
    _reload();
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
    final year = mode?.isSimple ?? false ? await _currentYear() : null;
    if (mounted && generation == _generation) setState(() => _year = year);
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
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: testId(
            'cockpit_year_card',
            Column(
              key: const Key('cockpit_year_card'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DuesYearHeader(year: year, accountantCloses: false),
                const SizedBox(height: AppSpacing.xs),
                FiscalYearPage.entryButton(context),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
