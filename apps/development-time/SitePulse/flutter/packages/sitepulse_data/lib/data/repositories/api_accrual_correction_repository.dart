import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';

import '../datasources/accrual_correction_remote_datasource.dart';
import '../datasources/sitepulse_api_client.dart';

/// Concrete [AccrualCorrectionRepository] backed by
/// [AccrualCorrectionRemoteDatasource].
class ApiAccrualCorrectionRepository implements AccrualCorrectionRepository {
  final AccrualCorrectionRemoteDatasource _datasource;

  ApiAccrualCorrectionRepository({
    SitePulseApiClient? client,
    AccrualCorrectionRemoteDatasource? datasource,
  }) : _datasource =
           datasource ?? AccrualCorrectionRemoteDatasource(client: client);

  @override
  Future<List<AccrualCorrection>> listCorrections() =>
      _datasource.listCorrections();

  @override
  Future<AccrualCorrection> requestCorrection(
    RequestAccrualCorrectionInput input,
  ) => _datasource.requestCorrection(input);

  @override
  Future<AccrualCorrection> decideCorrection(
    int id, {
    required bool approve,
    String? note,
  }) => _datasource.decideCorrection(id, approve: approve, note: note);

  @override
  Future<BulkTariffCorrectionResult> requestBulkTariffCorrection(
    String periodId,
    BulkTariffCorrectionInput input,
  ) => _datasource.requestBulkTariffCorrection(periodId, input);

  @override
  Future<List<DuesPeriodItem>> billingPeriods({String? siteId}) =>
      _datasource.billingPeriods(siteId: siteId);

  @override
  Future<List<HouseTypeTariff>> houseTypes({String? siteId}) =>
      _datasource.houseTypes(siteId: siteId);

  @override
  Future<List<HomeOwnerItem>> units({String? siteId}) =>
      _datasource.units(siteId: siteId);

  @override
  Future<ResidentStatement> unitStatement(String unitId) =>
      _datasource.unitStatement(unitId);
}
