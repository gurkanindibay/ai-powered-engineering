import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/reconciliation_confirm_outcome.dart';

export 'package:sitepulse_domain/domain/models/reconciliation_confirm_outcome.dart';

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

  /// Approves staged lines and returns the server's financial and notification outcome.
  /// Throws when the server refuses, so nothing is reported as approved.
  Future<ReconciliationConfirmOutcome?> confirmMatches({
    required String siteId,
    required List<String> matchIds,
    required List<ReconciliationQueueItem> matches,
    String? optionalMessage,
    required bool rememberSenderIban,
    required bool settlesOwnerCapitalDues,

    /// Debtor role per match id when the manager overrides the sender's role.
    Map<String, String> debtorAssignments,
  });

  /// The debtor role posting would settle for each line, by match id.
  Future<Map<String, ReconciliationPayer>> payerRoles({
    required String siteId,
    required List<ReconciliationQueueItem> items,
    Set<String>? selectedMatchIds,
    Map<String, String> debtorAssignments = const {},
    bool settlesOwnerCapitalDues = false,
  });
}
