import 'package:flutter/foundation.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../l10n/app_strings.dart';

/// An open month of the year with the checks of its close.
class OpenMonth {
  const OpenMonth(this.month, this.checks);

  final FiscalYearMonth month;
  final List<CloseCheckResult> checks;
}

/// State of one year close wizard session (FB-4): close the remaining months,
/// preview the figures, accept the warnings and close the year.
class YearCloseController extends ChangeNotifier {
  YearCloseController({
    required this.year,
    required this.repository,
    required this.periods,
  });

  final int year;
  final FiscalYearRepository repository;
  final PaymentsPhase3Repository periods;

  FiscalYearOverview? overview;
  CloseEvaluation? yearChecks;
  List<OpenMonth> openMonths = const [];
  FiscalYearSnapshot? preview;
  FiscalYearSnapshot? result;
  bool loading = false;
  bool busy = false;
  String? error;
  bool _disposed = false;

  bool get yearBlocked =>
      yearChecks?.checks.any((check) => check.isBlocked) ?? true;

  List<CloseCheckResult> get yearWarnings => [
    for (final check in yearChecks?.checks ?? const <CloseCheckResult>[])
      if (check.needsReason) check,
  ];

  /// A month's own checks block the close-through. The earlier-month check
  /// (C2) of a later month is cleared by closing oldest first.
  bool monthBlocked(int index) => openMonths[index].checks.any(
    (check) => check.isBlocked && !(index > 0 && check.checkId == 'C2'),
  );

  bool get monthsClosable =>
      openMonths.isNotEmpty &&
      List.generate(
        openMonths.length,
        monthBlocked,
      ).every((blocked) => !blocked);

  Future<void> load() => _run('Yıl sonu bilgileri yüklenemedi.', () async {
    await _refresh();
  }, initial: true);

  /// Months that were reopened; closing them again needs a "what changed" note.
  List<String> get reopenedMonths => [
    for (final open in openMonths)
      if (open.month.status == 'REOPENED') open.month.periodKey,
  ];

  /// Closes every open month through the last one of this year, oldest first.
  Future<void> closeRemainingMonths(
    List<AcceptedCloseWarning> warnings, {
    String? changeNote,
  }) => _run('Aylar kapatılamadı.', () async {
    await periods.closeBillingPeriodsThrough(
      openMonths.last.month.periodId!,
      acceptedWarnings: warnings,
      changeNote: changeNote,
    );
    await _refresh();
  });

  Future<void> closeYear(Map<String, String> reasons) =>
      _run('Yıl kapatılamadı.', () async {
        await repository.closeFiscalYear(year, reasons);
        result = await repository.fiscalYearSnapshot(year);
      });

  Future<void> _refresh() async {
    final years = await repository.fiscalYears();
    final current = years.firstWhere((item) => item.year == year);
    final checks = await repository.yearCloseChecks(year);
    final months = <OpenMonth>[];
    for (final month in current.months.where((month) => month.isClosable)) {
      final evaluation = await periods.billingPeriodCloseChecks(
        month.periodId!,
      );
      months.add(OpenMonth(month, evaluation.checks));
    }
    final figures = await repository.yearClosePreview(year);
    overview = current;
    yearChecks = checks;
    openMonths = months;
    preview = figures;
  }

  Future<void> _run(
    String failure,
    Future<void> Function() action, {
    bool initial = false,
  }) async {
    if (busy || loading) return;
    initial ? loading = true : busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } catch (cause, stackTrace) {
      AppLogger.warn(
        'Year close request failed',
        tag: 'YearClose',
        error: cause,
        stackTrace: stackTrace,
      );
      final code = PeriodRefusalCatalogue.parseCode(cause.toString());
      if (code != null) {
        error = '$failure ${PeriodRefusalCatalogue.forCode(code).messageTr}';
      } else if (cause is ApiException && cause.isPermissionDenied) {
        // Say why: e.g. only the assigned accountant closes the year (PM-1).
        error = AppStrings.userErrorMessage(cause);
      } else {
        error = failure;
      }
      // A refusal means the checks changed: show them as they are now.
      if (code != null) {
        try {
          await _refresh();
        } catch (refreshCause, refreshStack) {
          AppLogger.warn(
            'Year close checks could not be reloaded',
            tag: 'YearClose',
            error: refreshCause,
            stackTrace: refreshStack,
          );
        }
      }
    } finally {
      loading = false;
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
