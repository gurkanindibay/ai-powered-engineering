import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// Persistence boundary for bank catalogue and site bank-account settings.
abstract interface class ReconciliationRepository {
  Future<List<BankCatalogEntry>> banks();

  Future<SiteBankAccount?> bankAccount(String siteId);

  Future<SiteBankAccount?> saveBankAccount({
    required String siteId,
    required String bankCode,
    required String iban,
    required String accountHolder,
    required String configuredBy,
  });

  /// Debt per unit as a transfer with [valueDate] would find it.
  Future<ReconciliationDebtQuote> debtQuote({
    required String siteId,
    required DateTime valueDate,
  });

  Future<List<ReconciliationQueueItem>> stageQueue({
    required String siteId,
    required List<ReconciliationQueueItem> items,
  });

  /// Closes a staged statement line that must never be collected, keeping [reason].
  Future<ReconciliationQueueItem> rejectMatch({
    required String siteId,
    required String matchId,
    required String reason,
  });
}
