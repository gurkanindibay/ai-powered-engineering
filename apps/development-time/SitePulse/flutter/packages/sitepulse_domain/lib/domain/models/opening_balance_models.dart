// Opening balances of a site that joins mid-year (SPEC-010). Amounts are Decimal.
import 'package:decimal/decimal.dart';

import '../formatting/json_decimal.dart';

enum OpeningDebtor {
  owner('OWNER', 'Malik'),
  tenant('TENANT', 'Kiracı');

  const OpeningDebtor(this.code, this.label);
  final String code;
  final String label;

  static OpeningDebtor fromCode(String? code) =>
      code == tenant.code ? tenant : owner;
}

enum OpeningLineKind {
  debt('DEBT', 'Borç'),
  credit('CREDIT', 'Alacak');

  const OpeningLineKind(this.code, this.label);
  final String code;
  final String label;

  static OpeningLineKind fromCode(String? code) =>
      code == credit.code ? credit : debt;
}

/// The label of a debt carried over from before the opening date (OB-7).
const openingDebtLabel = 'Devir borcu';

String _two(int value) => value.toString().padLeft(2, '0');

/// `yyyy-MM-dd`, the API's date shape.
String apiDate(DateTime date) =>
    '${date.year}-${_two(date.month)}-${_two(date.day)}';

/// `gg.aa.yyyy`, the on-screen date shape.
String screenDate(DateTime date) =>
    '${_two(date.day)}.${_two(date.month)}.${date.year}';

/// One flat's earlier debt or credit.
class OpeningLine {
  final String unitId;
  final OpeningDebtor debtor;
  final OpeningLineKind kind;

  /// Original month `yyyy-MM`; only for a debt.
  final String? periodKey;
  final DateTime? dueDate;

  /// Remaining principal of a debt, or the amount of a credit.
  final Decimal principal;
  final Decimal lateFee;
  final String? note;

  const OpeningLine({
    required this.unitId,
    required this.debtor,
    required this.kind,
    this.periodKey,
    this.dueDate,
    required this.principal,
    required this.lateFee,
    this.note,
  });

  bool get isDebt => kind == OpeningLineKind.debt;
  Decimal get total => principal + lateFee;

  factory OpeningLine.fromJson(Map<String, dynamic> json) => OpeningLine(
    unitId: json['unit_id']?.toString() ?? '',
    debtor: OpeningDebtor.fromCode(json['debtor_type']?.toString()),
    kind: OpeningLineKind.fromCode(json['kind']?.toString()),
    periodKey: json['period_key']?.toString(),
    dueDate: DateTime.tryParse(json['due_date']?.toString() ?? ''),
    principal: readDecimal(json, 'principal'),
    lateFee: readDecimal(json, 'late_fee'),
    note: json['note']?.toString(),
  );

  Map<String, dynamic> toJson() => {
    'unit_id': unitId,
    'debtor_type': debtor.code,
    'kind': kind.code,
    if (periodKey != null) 'period_key': periodKey,
    if (dueDate != null) 'due_date': apiDate(dueDate!),
    'principal': principal.toString(),
    'late_fee': lateFee.toString(),
    if (note != null) 'note': note,
  };
}

/// What the manager enters; saving replaces the previous draft.
class OpeningDraft {
  final DateTime openingDate;
  final Decimal cash;
  final Decimal bank;
  final Decimal reserve;
  final Decimal vendorPayables;
  final List<OpeningLine> lines;

  const OpeningDraft({
    required this.openingDate,
    required this.cash,
    required this.bank,
    required this.reserve,
    required this.vendorPayables,
    required this.lines,
  });

  Decimal get totalDebts => _sum(OpeningLineKind.debt);
  Decimal get totalCredits => _sum(OpeningLineKind.credit);

  Decimal _sum(OpeningLineKind kind) => lines
      .where((line) => line.kind == kind)
      .fold(Decimal.zero, (sum, line) => sum + line.total);

  Map<String, dynamic> toJson() => {
    'opening_date': apiDate(openingDate),
    'cash': cash.toString(),
    'bank': bank.toString(),
    'reserve': reserve.toString(),
    'vendor_payables': vendorPayables.toString(),
    'lines': [for (final line in lines) line.toJson()],
  };
}

/// A flat balances can be entered for.
class OpeningUnit {
  final String unitId;
  final String block;
  final int unitNumber;
  final bool hasTenant;

  const OpeningUnit({
    required this.unitId,
    required this.block,
    required this.unitNumber,
    this.hasTenant = false,
  });

  factory OpeningUnit.fromJson(Map<String, dynamic> json) => OpeningUnit(
    unitId: json['unit_id']?.toString() ?? '',
    block: json['block']?.toString() ?? '',
    unitNumber: (json['unit_number'] as num?)?.toInt() ?? 0,
    hasTenant: json['has_tenant'] == true,
  );
}

class OpeningBalances {
  /// Null until a draft is saved.
  final OpeningDraft? draft;
  final bool confirmed;
  final int fiscalYearStartMonth;
  final List<OpeningUnit> units;

  const OpeningBalances({
    this.draft,
    this.confirmed = false,
    this.fiscalYearStartMonth = 1,
    this.units = const [],
  });

  factory OpeningBalances.fromJson(Map<String, dynamic> json) {
    final opening = json['opening'] as Map<String, dynamic>?;
    final date = DateTime.tryParse(opening?['opening_date']?.toString() ?? '');
    return OpeningBalances(
      draft: opening == null || date == null
          ? null
          : OpeningDraft(
              openingDate: date,
              cash: readDecimal(opening, 'cash'),
              bank: readDecimal(opening, 'bank'),
              reserve: readDecimal(opening, 'reserve'),
              vendorPayables: readDecimal(opening, 'vendor_payables'),
              lines: [
                for (final line in opening['lines'] as List<dynamic>? ?? [])
                  OpeningLine.fromJson(line as Map<String, dynamic>),
              ],
            ),
      confirmed: opening?['status'] == 'CONFIRMED',
      fiscalYearStartMonth:
          (json['fiscal_year_start_month'] as num?)?.toInt() ?? 1,
      units: [
        for (final unit in json['units'] as List<dynamic>? ?? [])
          OpeningUnit.fromJson(unit as Map<String, dynamic>),
      ],
    );
  }
}

/// The first fiscal year an opening date gives (OB-2): from the date to the day
/// before the next fiscal-year start, named for the year it ends in.
({int year, DateTime start, DateTime end}) firstFiscalYear(
  DateTime openingDate,
  int startMonth,
) {
  final startYear = openingDate.month < startMonth
      ? openingDate.year
      : openingDate.year + 1;
  final end = DateTime(startYear, startMonth, 0);
  return (year: end.year, start: openingDate, end: end);
}

/// The dates a site may open on (OB-1): month starts up to next month, newest
/// first.
List<DateTime> openingDateOptions(DateTime today, {int back = 36}) => [
  for (var offset = 1; offset >= -back; offset--)
    DateTime(today.year, today.month + offset, 1),
];
