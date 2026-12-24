part of 'dues_models.dart';

class DebtAgingBracketDto {
  final String unitId;
  final String unitLabel;
  final String residentName;
  final String debtorType;
  final Decimal currentDue;
  final Decimal overdue1to30Days;
  final Decimal overdue31to60Days;
  final Decimal overdue60PlusDays;
  final Decimal accruedDelayPenalty;
  final Decimal totalOutstanding;

  const DebtAgingBracketDto({
    required this.unitId,
    required this.unitLabel,
    required this.residentName,
    required this.debtorType,
    required this.currentDue,
    required this.overdue1to30Days,
    required this.overdue31to60Days,
    required this.overdue60PlusDays,
    required this.accruedDelayPenalty,
    required this.totalOutstanding,
  });

  factory DebtAgingBracketDto.fromJson(Map<String, dynamic> json) {
    return DebtAgingBracketDto(
      unitId: json['unit_id']?.toString() ?? '',
      unitLabel: json['unit_label']?.toString() ?? '',
      residentName: json['resident_name']?.toString() ?? '',
      debtorType: json['debtor_type']?.toString() ?? 'TENANT',
      currentDue: readDecimal(json, 'current_due'),
      overdue1to30Days: readDecimal(json, 'overdue_1_30_days'),
      overdue31to60Days: readDecimal(json, 'overdue_31_60_days'),
      overdue60PlusDays: readDecimal(json, 'overdue_60_plus_days'),
      accruedDelayPenalty: readDecimal(json, 'accrued_delay_penalty'),
      totalOutstanding: readDecimal(json, 'total_outstanding'),
    );
  }
}

class DebtAgingReportDto {
  final DateTime asOfDate;
  final Decimal totalCurrent;
  final Decimal total1to30Days;
  final Decimal total31to60Days;
  final Decimal total60PlusDays;
  final Decimal totalPenalty;
  final Decimal grandTotal;
  final List<DebtAgingBracketDto> brackets;

  const DebtAgingReportDto({
    required this.asOfDate,
    required this.totalCurrent,
    required this.total1to30Days,
    required this.total31to60Days,
    required this.total60PlusDays,
    required this.totalPenalty,
    required this.grandTotal,
    required this.brackets,
  });

  factory DebtAgingReportDto.fromJson(Map<String, dynamic> json) {
    var rawBrackets = json['brackets'];
    List<DebtAgingBracketDto> list = [];
    if (rawBrackets is List) {
      list = rawBrackets
          .map((b) => DebtAgingBracketDto.fromJson(b as Map<String, dynamic>))
          .toList();
    }

    return DebtAgingReportDto(
      asOfDate: json['as_of_date'] != null
          ? DateTime.tryParse(json['as_of_date'].toString()) ?? DateTime.now()
          : DateTime.now(),
      totalCurrent: readDecimal(json, 'total_current'),
      total1to30Days: readDecimal(json, 'total_1_30_days'),
      total31to60Days: readDecimal(json, 'total_31_60_days'),
      total60PlusDays: readDecimal(json, 'total_60_plus_days'),
      totalPenalty: readDecimal(json, 'total_penalty'),
      grandTotal: readDecimal(json, 'grand_total'),
      brackets: list,
    );
  }
}

// ---------------------------------------------------------------------------
// EPIC-10: Capital Expenditure & Fixtures (Demirbaş Yönetimi) Models
// ---------------------------------------------------------------------------
