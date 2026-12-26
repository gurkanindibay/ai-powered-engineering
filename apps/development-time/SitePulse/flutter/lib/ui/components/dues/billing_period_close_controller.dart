import 'package:flutter/foundation.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_data/logging/app_logger.dart';

import '../../../repository_registry.dart';

enum CloseThroughResult { success, conflict, failure }

// period-refusal: shown by dues_close_wizard.dart
class BillingPeriodCloseController extends ChangeNotifier {
  BillingPeriodCloseController({PaymentsPhase3Repository? repository})
    : _repository = repository;

  PaymentsPhase3Repository? _repository;
  PaymentsPhase3Repository get repository => _repo;
  PaymentsPhase3Repository get _repo =>
      _repository ??= RepositoryRegistry.paymentsPhase3();
  BillingPeriodClosePolicy? _policy;
  BillingPeriodClosePolicy? get policy => _policy;
  PeriodRefusalCode? _lastRefusalCode;
  PeriodRefusalCode? get lastRefusalCode => _lastRefusalCode;

  /// Bumped after a mode switch so open screens read the mode again.
  static final ValueNotifier<int> siteModeRevision = ValueNotifier<int>(0);

  /// Bumped after a reopen decision so open month lists read the months again.
  static final ValueNotifier<int> periodsRevision = ValueNotifier<int>(0);

  /// Null when it cannot be read; callers then show the standard presentation,
  /// which hides nothing.
  Future<SiteModeStatus?> loadSiteMode() async {
    try {
      return await _repo.siteMode();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Site mode request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<SiteModeStatus?> switchSiteMode({required bool simple}) async {
    try {
      final status = await _repo.updateSiteMode(simple: simple);
      siteModeRevision.value++;
      return status;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Site mode update failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<BillingPeriodClosePolicy?> loadPolicy() async {
    try {
      _policy = await _repo.billingPeriodClosePolicy();
      notifyListeners();
      return _policy;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Billing period close policy request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<bool> savePolicy(BillingPeriodClosePolicy policy) async {
    try {
      _policy = await _repo.updateBillingPeriodClosePolicy(policy);
      notifyListeners();
      return true;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Billing period close policy update failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  Future<CloseEvaluation?> evaluateClose(String periodId) async {
    try {
      return await _repo.billingPeriodCloseChecks(periodId);
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Billing period close checks request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<bool> closePeriod(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) async {
    try {
      _lastRefusalCode = null;
      await _repo.closeBillingPeriod(
        periodId,
        acceptedWarnings: acceptedWarnings,
        changeNote: changeNote,
      );
      return true;
    } catch (error, stackTrace) {
      _lastRefusalCode = PeriodRefusalCatalogue.parseCode(error.toString());
      AppLogger.warn(
        'Billing period close request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  Future<CloseThroughResult> closeThrough(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) async {
    try {
      _lastRefusalCode = null;
      await _repo.closeBillingPeriodsThrough(
        periodId,
        acceptedWarnings: acceptedWarnings,
        changeNote: changeNote,
      );
      return CloseThroughResult.success;
    } catch (error, stackTrace) {
      _lastRefusalCode = PeriodRefusalCatalogue.parseCode(error.toString());
      AppLogger.warn(
        'Billing periods close-through request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      return error is ApiException && error.isConflict
          ? CloseThroughResult.conflict
          : CloseThroughResult.failure;
    }
  }
}
