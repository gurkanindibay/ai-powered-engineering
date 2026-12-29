import 'package:decimal/decimal.dart';

import '../formatting/json_decimal.dart';

/// The signed-in resident's own figures for one closed fiscal year (#1813).
class ResidentYearStatement {
  final int fiscalYear;
  final bool isFinal;
  final String debtorType;
  final Decimal openingBalance;
  final Decimal charges;
  final Decimal lateFees;

  /// Waivers, write-offs and corrections; negative when they reduce the debt.
  final Decimal adjustments;
  final Decimal paid;
  final Decimal closingBalance;
  final Decimal advanceBalance;

  const ResidentYearStatement({
    required this.fiscalYear,
    required this.isFinal,
    required this.debtorType,
    required this.openingBalance,
    required this.charges,
    required this.lateFees,
    required this.adjustments,
    required this.paid,
    required this.closingBalance,
    required this.advanceBalance,
  });

  factory ResidentYearStatement.fromJson(Map<String, dynamic> json) =>
      ResidentYearStatement(
        fiscalYear: (json['fiscal_year'] as num).toInt(),
        isFinal: json['is_final'] == true,
        debtorType: json['debtor_type'] as String? ?? 'OWNER',
        openingBalance: readDecimal(json, 'opening_balance'),
        charges: readDecimal(json, 'charges'),
        lateFees: readDecimal(json, 'late_fees'),
        adjustments: readDecimal(json, 'adjustments'),
        paid: readDecimal(json, 'paid'),
        closingBalance: readDecimal(json, 'closing_balance'),
        advanceBalance: readDecimal(json, 'advance_balance'),
      );
}
