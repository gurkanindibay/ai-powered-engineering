import 'package:flutter/foundation.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';

/// ViewModel for listing, requesting, and deciding accrual corrections
/// (`STORY-07-11`), including `RESPONSIBILITY_TRANSFER` and `EC-6` bulk tariff
/// corrections.
class AccrualCorrectionsViewModel extends ChangeNotifier {
  final AccrualCorrectionRepository repository;
  final String? siteId;

  AccrualCorrectionsViewModel({
    required this.repository,
    this.siteId,
  });

  bool _loading = false;
  bool _submitting = false;
  int? _decidingId;
  Object? _error;
  String _statusFilter = 'ALL';
  String? _kindFilter;
  List<AccrualCorrection> _corrections = const [];
  bool _disposed = false;

  bool get loading => _loading;
  bool get submitting => _submitting;
  int? get decidingId => _decidingId;
  Object? get error => _error;
  String get statusFilter => _statusFilter;
  String? get kindFilter => _kindFilter;
  List<AccrualCorrection> get corrections => _corrections;

  int get totalCount => _corrections.length;
  int get pendingCount => _corrections.where((c) => c.isPending).length;
  int get approvedCount => _corrections.where((c) => c.isApproved).length;
  int get rejectedCount => _corrections.where((c) => c.isRejected).length;

  List<AccrualCorrection> get filteredCorrections {
    final items = _corrections.where((c) {
      if (_statusFilter != 'ALL' && c.status != _statusFilter) return false;
      if (_kindFilter != null && c.kind != _kindFilter) return false;
      return true;
    }).toList();
    items.sort((a, b) => b.id.compareTo(a.id));
    return items;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void setStatusFilter(String status) {
    if (_statusFilter == status) return;
    _statusFilter = status;
    _notify();
  }

  void setKindFilter(String? kind) {
    if (_kindFilter == kind) return;
    _kindFilter = kind;
    _notify();
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    _notify();
    try {
      final rows = await repository.listCorrections();
      if (_disposed) return;
      _corrections = rows;
    } catch (error, stackTrace) {
      if (_disposed) return;
      AppLogger.warn(
        'Accrual corrections load failed',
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

  Future<AccrualCorrection> requestCorrection(
    RequestAccrualCorrectionInput input,
  ) async {
    _submitting = true;
    _notify();
    try {
      final created = await repository.requestCorrection(input);
      if (!_disposed) {
        _corrections = [created, ..._corrections];
      }
      return created;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accrual correction request failed',
        tag: 'DuesGovernance',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    } finally {
      if (!_disposed) {
        _submitting = false;
        _notify();
      }
    }
  }

  Future<AccrualCorrection> decideCorrection(
    int id, {
    required bool approve,
    String? note,
  }) async {
    _decidingId = id;
    _notify();
    try {
      final updated = await repository.decideCorrection(
        id,
        approve: approve,
        note: note,
      );
      if (!_disposed) {
        _corrections = [
          for (final item in _corrections) item.id == id ? updated : item,
        ];
      }
      return updated;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accrual correction decision failed',
        tag: 'DuesGovernance',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    } finally {
      if (!_disposed) {
        _decidingId = null;
        _notify();
      }
    }
  }

  Future<BulkTariffCorrectionResult> previewBulkTariffCorrection(
    String periodId,
    BulkTariffCorrectionInput input,
  ) => repository.requestBulkTariffCorrection(periodId, input);

  Future<BulkTariffCorrectionResult> requestBulkTariffCorrection(
    String periodId,
    BulkTariffCorrectionInput input,
  ) async {
    _submitting = true;
    _notify();
    try {
      final result = await repository.requestBulkTariffCorrection(
        periodId,
        input,
      );
      if (!_disposed && result.corrections.isNotEmpty) {
        final existingIds = _corrections.map((c) => c.id).toSet();
        _corrections = [
          ...result.corrections.where((c) => !existingIds.contains(c.id)),
          ..._corrections,
        ];
      }
      return result;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Bulk tariff correction request failed',
        tag: 'DuesGovernance',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    } finally {
      if (!_disposed) {
        _submitting = false;
        _notify();
      }
    }
  }

  Future<List<DuesPeriodItem>> loadClosedBillingPeriods() async {
    final periods = await repository.billingPeriods(siteId: siteId);
    return periods.where((p) {
      final status = p.periodStatus;
      return status == DuesPeriodStatus.closed ||
          status == DuesPeriodStatus.locked;
    }).toList();
  }

  Future<List<HouseTypeTariff>> loadHouseTypes() =>
      repository.houseTypes(siteId: siteId);

  Future<List<HomeOwnerItem>> loadUnits() =>
      repository.units(siteId: siteId);

  Future<ResidentStatement> loadUnitStatement(String unitId) =>
      repository.unitStatement(unitId);
}
