import '../models/opening_balance_models.dart';

/// The opening balances of the signed-in site (SPEC-010).
abstract interface class OpeningBalanceRepository {
  Future<OpeningBalances> load();

  /// Replaces the draft; a draft affects nothing.
  Future<OpeningBalances> saveDraft(OpeningDraft draft);

  /// Posts the saved draft, once.
  Future<OpeningBalances> confirm();

  /// Replaces one confirmed figure, with a reason.
  Future<OpeningBalances> correct(OpeningCorrectionRequest request);
}
