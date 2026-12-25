import 'package:decimal/decimal.dart';

typedef FinanceVendor = ({
  int id,
  String name,
  String taxId,
  bool active,
  String? iban,
  String? email,
  String? phone,
});
typedef FinanceAccount = ({String code, String name});
typedef ExpenseDraft = ({
  int vendorId,
  String invoiceNumber,
  DateTime invoiceDate,
  DateTime? dueDate,
  String category,
  Decimal net,
  Decimal vat,
  String? description,
  String? documentRef,
  bool postInOpenMonth,
});
typedef JournalPosting = ({String code, Decimal debit, Decimal credit});
typedef JournalDraft = ({
  DateTime? date,
  String kind,
  String description,
  List<JournalPosting> lines,
});
typedef FinanceJournalLine = ({
  String code,
  String name,
  Decimal debit,
  Decimal credit,
});
typedef FinanceJournalEntry = ({
  String id,
  String date,
  String reference,
  String source,
  String description,
  String? unitId,
  String? unitLabel,
  List<FinanceJournalLine> lines,
});
typedef FinanceBudgetRow = ({
  String category,
  Decimal budgeted,
  Decimal actual,
  Decimal variance,
});
typedef FinanceBudgetReport = ({
  int year,
  Decimal totalBudgeted,
  Decimal totalActual,
  List<FinanceBudgetRow> rows,
});
typedef FinanceReserveReport = ({
  int year,
  Decimal target,
  Decimal allocated,
  Decimal used,
  Decimal balance,
});
typedef DunningStep = ({int days, String channel, String kind});
typedef FinanceDunningPolicy = ({bool enabled, List<DunningStep> steps});
typedef FinanceDunningAction = ({
  int id,
  String dueId,
  String unitLabel,
  String debtorName,
  String period,
  String date,
  String kind,
  String channel,
  String outcome,
});
typedef RetentionCategory = ({
  String category,
  int months,
  int expired,
  bool purgeable,
});
typedef FinanceRetentionReview = ({List<RetentionCategory> rows, int purged});

enum AdjustmentKind {
  penaltyWaiver('PENALTY_WAIVER'),
  principalWriteOff('PRINCIPAL_WRITE_OFF');

  const AdjustmentKind(this.code);
  final String code;
}
