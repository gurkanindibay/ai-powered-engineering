import '../models/accrual_correction.dart';
import '../models/dues_models.dart';
import '../models/payments_phase2_models.dart';

/// Repository contract for accrual corrections (`STORY-07-11`) and closed-period
/// bulk tariff corrections (`EC-6`).
abstract interface class AccrualCorrectionRepository {
  Future<List<AccrualCorrection>> listCorrections();

  Future<AccrualCorrection> requestCorrection(
    RequestAccrualCorrectionInput input,
  );

  Future<AccrualCorrection> decideCorrection(
    int id, {
    required bool approve,
    String? note,
  });

  Future<BulkTariffCorrectionResult> requestBulkTariffCorrection(
    String periodId,
    BulkTariffCorrectionInput input,
  );

  Future<List<DuesPeriodItem>> billingPeriods({String? siteId});

  Future<List<HouseTypeTariff>> houseTypes({String? siteId});

  Future<List<HomeOwnerItem>> units({String? siteId});

  Future<ResidentStatement> unitStatement(String unitId);
}
