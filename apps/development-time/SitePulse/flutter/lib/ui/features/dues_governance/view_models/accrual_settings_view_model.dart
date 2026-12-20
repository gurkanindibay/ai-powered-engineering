import 'package:flutter/foundation.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/models/accrual_schedule.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_settings_repository.dart';

/// ViewModel for site-level dues proration policy (`STORY-07-09`) and
/// recurring accrual schedule (`STORY-07-10`).
class AccrualSettingsViewModel extends ChangeNotifier {
  final AccrualSettingsRepository repository;
  final String? siteId;

  AccrualSettingsViewModel({
    required this.repository,
    this.siteId,
  });

  bool _loading = false;
  bool _savingProration = false;
  bool _savingSchedule = false;
  Object? _error;
  bool _prorationEnabled = false;
  AccrualSchedule _schedule = const AccrualSchedule.defaults();
  AccrualSchedule _draftSchedule = const AccrualSchedule.defaults();
  bool _disposed = false;

  bool get loading => _loading;
  bool get savingProration => _savingProration;
  bool get savingSchedule => _savingSchedule;
  Object? get error => _error;
  bool get prorationEnabled => _prorationEnabled;
  AccrualSchedule get schedule => _schedule;
  AccrualSchedule get draftSchedule => _draftSchedule;
  bool get hasScheduleChanges => _draftSchedule != _schedule;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    _notify();
    try {
      final results = await Future.wait<Object>([
        repository.prorationPolicy(siteId: siteId),
        repository.accrualSchedule(),
      ]);
      if (_disposed) return;
      _prorationEnabled = results[0] as bool;
      _schedule = results[1] as AccrualSchedule;
      _draftSchedule = _schedule;
    } catch (error, stackTrace) {
      if (_disposed) return;
      AppLogger.warn(
        'Accrual settings load failed',
        tag: 'DuesGovernance',
        error: error,
        stackTrace: stackTrace,
      );
      _error = error;
    } finally {
      if (!_disposed) {
        _loading = false;
        _notify();
      }
    }
  }

  Future<bool> setProrationEnabled(bool enabled) async {
    if (_savingProration) return _prorationEnabled;
    _savingProration = true;
    _notify();
    try {
      final updated = await repository.setProrationPolicy(
        enabled,
        siteId: siteId,
      );
      if (!_disposed) {
        _prorationEnabled = updated;
      }
      return updated;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Proration policy update failed',
        tag: 'DuesGovernance',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    } finally {
      if (!_disposed) {
        _savingProration = false;
        _notify();
      }
    }
  }

  void updateDraft(AccrualSchedule next) {
    _draftSchedule = next;
    _notify();
  }

  void resetDraft() {
    _draftSchedule = _schedule;
    _notify();
  }

  Future<AccrualSchedule> saveSchedule() async {
    final validationError = _draftSchedule.validate();
    if (validationError != null) {
      throw StateError(validationError);
    }
    _savingSchedule = true;
    _notify();
    try {
      final saved = await repository.updateAccrualSchedule(_draftSchedule);
      if (!_disposed) {
        _schedule = saved;
        _draftSchedule = saved;
      }
      return saved;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accrual schedule update failed',
        tag: 'DuesGovernance',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    } finally {
      if (!_disposed) {
        _savingSchedule = false;
        _notify();
      }
    }
  }
}
