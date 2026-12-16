import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';

/// One active bank account and the statement balance recorded for it.
class StatementBalanceAccount {
  final String id;
  final String bankName;
  final String iban;
  final Decimal? closingBalance;

  const StatementBalanceAccount({
    required this.id,
    required this.bankName,
    required this.iban,
    this.closingBalance,
  });

  factory StatementBalanceAccount.fromJson(Map<String, dynamic> json) =>
      StatementBalanceAccount(
        id: json['id'] as String? ?? '',
        bankName: json['bank_name'] as String? ?? '',
        iban: json['iban'] as String? ?? '',
        closingBalance: json['closing_balance'] == null
            ? null
            : readDecimal(json, 'closing_balance'),
      );
}

/// Every active account at a fiscal year end (YC3).
class YearEndStatementBalances {
  /// The last day of the fiscal year, as `yyyy-MM-dd`.
  final String businessDate;
  /// SitePulse's internal bank ledger balance on `businessDate`, if provided.
  final Decimal? ledgerBalance;
  final List<StatementBalanceAccount> accounts;

  const YearEndStatementBalances({
    required this.businessDate,
    this.ledgerBalance,
    required this.accounts,
  });

  factory YearEndStatementBalances.fromJson(Map<String, dynamic> json) =>
      YearEndStatementBalances(
        businessDate: json['business_date'] as String? ?? '',
        ledgerBalance: json['ledger_balance'] == null
            ? null
            : readDecimal(json, 'ledger_balance'),
        accounts: (json['accounts'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()
            .map(StatementBalanceAccount.fromJson)
            .toList(growable: false),
      );
}

/// Reads and records year-end bank statement balances.
abstract interface class StatementBalanceRepository {
  Future<YearEndStatementBalances> yearEndStatements(int year);

  Future<void> recordStatementBalance({
    required String accountId,
    required String businessDate,
    required Decimal closingBalance,
  });
}
