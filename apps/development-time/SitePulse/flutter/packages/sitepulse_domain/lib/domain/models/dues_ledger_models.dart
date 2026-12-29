part of 'dues_models.dart';

class DuesLiability {
  final String id;
  final String unitId;
  final String period;
  final Decimal principalAmount;
  final Decimal delayPenalty;

  /// Delay fee already collected on this month; shown for paid months.
  final Decimal? paidPenalty;
  final Decimal totalAmount;
  final DateTime dueDate;
  final int daysOverdue;
  final DebtStatus status;
  final DebtorType debtorType;
  final ExpenseType expenseType;

  /// Server state code of the month [period] names, when it has a record.
  final String? periodStatus;

  const DuesLiability({
    required this.id,
    required this.unitId,
    required this.period,
    required this.principalAmount,
    required this.delayPenalty,
    this.paidPenalty,
    required this.totalAmount,
    required this.dueDate,
    this.daysOverdue = 0,
    required this.status,
    this.debtorType = DebtorType.tenant,
    this.expenseType = ExpenseType.operationalDues,
    this.periodStatus,
  });

  DuesLiability copyWith({
    String? id,
    String? unitId,
    String? period,
    Decimal? principalAmount,
    Decimal? delayPenalty,
    Decimal? paidPenalty,
    Decimal? totalAmount,
    DateTime? dueDate,
    int? daysOverdue,
    DebtStatus? status,
    DebtorType? debtorType,
    ExpenseType? expenseType,
    // A function, so that a caller can also clear it.
    String? Function()? periodStatus,
  }) {
    return DuesLiability(
      id: id ?? this.id,
      unitId: unitId ?? this.unitId,
      period: period ?? this.period,
      principalAmount: principalAmount ?? this.principalAmount,
      delayPenalty: delayPenalty ?? this.delayPenalty,
      paidPenalty: paidPenalty ?? this.paidPenalty,
      totalAmount: totalAmount ?? this.totalAmount,
      dueDate: dueDate ?? this.dueDate,
      daysOverdue: daysOverdue ?? this.daysOverdue,
      status: status ?? this.status,
      debtorType: debtorType ?? this.debtorType,
      expenseType: expenseType ?? this.expenseType,
      periodStatus: periodStatus == null ? this.periodStatus : periodStatus(),
    );
  }
}

/// One of the flats a resident is tied to, with what they owe on it (#1711).
class MyUnit {
  final String unitId;
  final String block;
  final int unitNo;
  final Decimal outstanding;

  /// Open tenant charges the resident is jointly liable for on this flat
  /// (KMK 22); never part of [outstanding].
  final Decimal? jointlyLiable;

  /// Due date of the resident's oldest own open debt on this flat.
  final DateTime? oldestDueDate;
  final String? virtualIban;

  const MyUnit({
    required this.unitId,
    required this.block,
    required this.unitNo,
    required this.outstanding,
    this.jointlyLiable,
    this.oldestDueDate,
    this.virtualIban,
  });

  factory MyUnit.fromJson(Map<String, dynamic> json) => MyUnit(
    unitId: json['unit_id'] as String? ?? '',
    block: json['block'] as String? ?? '',
    unitNo: (json['unit_number'] as num?)?.toInt() ?? 0,
    outstanding: readDecimal(json, 'outstanding'),
    jointlyLiable: readDecimalOrNull(json, 'jointly_liable'),
    oldestDueDate: DateTime.tryParse(json['oldest_due_date']?.toString() ?? ''),
    virtualIban: json['virtual_iban'] as String?,
  );
}

class CapitalDuesSummary {
  final String projectId;
  final String projectTitle;
  final Decimal outstandingBalance;

  const CapitalDuesSummary({
    required this.projectId,
    required this.projectTitle,
    required this.outstandingBalance,
  });

  factory CapitalDuesSummary.fromJson(Map<String, dynamic> json) =>
      CapitalDuesSummary(
        projectId: json['project_id'] as String? ?? '',
        projectTitle: json['project_title'] as String? ?? '',
        outstandingBalance: readDecimal(json, 'outstanding_balance'),
      );
}

class ApartmentUnit {
  final String id;
  final String siteId;
  final String siteName;
  final String block;
  final int unitNo;
  final int floor;
  final int landShare;
  final String ownerName;
  final String tenantName;
  final String? virtualIban;
  final Decimal? advancePayment;

  final Decimal? _jointlyLiableTotal;

  /// Tenant charges the resident is jointly liable for (KMK 22).
  Decimal get jointlyLiableTotal => _jointlyLiableTotal ?? Decimal.zero;

  static const empty = ApartmentUnit(
    id: '',
    siteId: '',
    siteName: '',
    block: '',
    unitNo: 0,
    floor: 0,
    landShare: 0,
    ownerName: '',
    tenantName: '',
  );

  const ApartmentUnit({
    required this.id,
    this.siteId = '',
    required this.siteName,
    required this.block,
    required this.unitNo,
    required this.floor,
    required this.landShare,
    required this.ownerName,
    required this.tenantName,
    this.virtualIban,
    this.advancePayment,
    Decimal? jointlyLiableTotal,
  }) : _jointlyLiableTotal = jointlyLiableTotal;

  Decimal get advanceBalance => advancePayment ?? Decimal.zero;
  bool get hasAdvancePayment => (advancePayment ?? Decimal.zero) > Decimal.zero;
  String get displayLabel =>
      block.isNotEmpty && unitNo > 0 ? unitLabel(block, unitNo) : '';
  String get unitNumber => unitNo > 0 ? unitNo.toString() : '';

  /// Another of the resident's flats; money of the previous one is dropped.
  ApartmentUnit viewing(MyUnit other) => copyWith(
    id: other.unitId,
    block: other.block,
    unitNo: other.unitNo,
    virtualIban: other.virtualIban ?? '',
    advancePayment: Decimal.zero,
    jointlyLiableTotal: Decimal.zero,
  );

  ApartmentUnit copyWith({
    String? id,
    String? siteId,
    String? siteName,
    String? block,
    int? unitNo,
    int? floor,
    int? landShare,
    String? ownerName,
    String? tenantName,
    String? virtualIban,
    Decimal? advancePayment,
    Decimal? jointlyLiableTotal,
  }) {
    return ApartmentUnit(
      id: id ?? this.id,
      siteId: siteId ?? this.siteId,
      siteName: siteName ?? this.siteName,
      block: block ?? this.block,
      unitNo: unitNo ?? this.unitNo,
      floor: floor ?? this.floor,
      landShare: landShare ?? this.landShare,
      ownerName: ownerName ?? this.ownerName,
      tenantName: tenantName ?? this.tenantName,
      virtualIban: virtualIban ?? this.virtualIban,
      advancePayment: advancePayment ?? this.advancePayment,
      jointlyLiableTotal: jointlyLiableTotal ?? this.jointlyLiableTotal,
    );
  }
}

class AccountTransactionItem {
  final String id;
  final String title;
  final String subtitle;
  final Decimal amount;
  final String date;
  final bool isCredit;

  /// The row moves advance balance onto a debt.
  final bool isAdvanceOffset;

  /// The receipt the backend issued for this payment; `id` is the bank's transaction id.
  final String? receiptNumber;

  const AccountTransactionItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.date,
    required this.isCredit,
    this.isAdvanceOffset = false,
    this.receiptNumber,
  });

  /// True for the itemised KMK delay-penalty row (`<due id>-penalty`).
  bool get isDelayPenalty => id.endsWith('-penalty');

  String get amountStr {
    // Advance spent on a debt is not money paid in (#1751).
    if (isAdvanceOffset) return '-${MoneyFormatter.format(amount.abs())}';
    if (isCredit || isDelayPenalty) {
      return MoneyFormatter.formatCredit(amount);
    }
    return MoneyFormatter.format(amount.abs());
  }

  factory AccountTransactionItem.fromJson(Map<String, dynamic> json) {
    return AccountTransactionItem(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'Aidat Hareketi',
      subtitle: json['subtitle'] as String? ?? '',
      amount: readDecimal(json, 'amount'),
      date: json['date'] as String? ?? 'Bugün',
      isCredit: json['is_credit'] as bool? ?? false,
      isAdvanceOffset: json['is_advance_offset'] as bool? ?? false,
      receiptNumber: json['receipt_number'] as String?,
    );
  }
}

class ComplexCollectionSummary {
  final Decimal totalExpected;
  final Decimal totalCollected;
  final Decimal totalOverdueWithInterest;
  final Decimal totalAdvanceBalance;
  final Decimal olderDebtTotal;

  /// Open debt outside the selected and earlier periods.
  final Decimal otherDebtTotal;
  final int paidUnitsCount;

  /// Units past due, including debt carried from earlier periods.
  final int overdueUnitsCount;

  /// Units still owing the selected period, whether or not it is due yet.
  final int unpaidUnitsCount;
  final int totalDebtUnitsCount;
  final int totalUnitsCount;

  ComplexCollectionSummary({
    Decimal? totalExpected,
    Decimal? totalCollected,
    Decimal? totalOverdueWithInterest,
    Decimal? totalAdvanceBalance,
    Decimal? olderDebtTotal,
    Decimal? otherDebtTotal,
    this.paidUnitsCount = 0,
    this.overdueUnitsCount = 0,
    this.unpaidUnitsCount = 0,
    this.totalDebtUnitsCount = 0,
    this.totalUnitsCount = 0,
  }) : totalExpected = totalExpected ?? Decimal.zero,
       totalCollected = totalCollected ?? Decimal.zero,
       totalOverdueWithInterest = totalOverdueWithInterest ?? Decimal.zero,
       totalAdvanceBalance = totalAdvanceBalance ?? Decimal.zero,
       olderDebtTotal = olderDebtTotal ?? Decimal.zero,
       otherDebtTotal = otherDebtTotal ?? Decimal.zero;

  factory ComplexCollectionSummary.zero({int totalUnitsCount = 0}) =>
      ComplexCollectionSummary(
        totalExpected: Decimal.zero,
        totalCollected: Decimal.zero,
        totalOverdueWithInterest: Decimal.zero,
        totalAdvanceBalance: Decimal.zero,
        olderDebtTotal: Decimal.zero,
        paidUnitsCount: 0,
        overdueUnitsCount: 0,
        totalDebtUnitsCount: 0,
        totalUnitsCount: totalUnitsCount,
      );

  int get collectionRatePercent {
    if (totalExpected == Decimal.zero) return 0;
    final ratio = (totalCollected * Decimal.fromInt(100) / totalExpected);
    return ratio.round().toInt();
  }

  int get collectionPercentage => collectionRatePercent;

  /// The unrounded rate, for display.
  Decimal get collectionRate => totalExpected == Decimal.zero
      ? Decimal.zero
      : (totalCollected * Decimal.fromInt(100) / totalExpected).toDecimal(
          scaleOnInfinitePrecision: 4,
        );
  Decimal get totalOverdueAmount => totalOverdueWithInterest;
  Decimal get totalOpenReceivable =>
      totalOverdueWithInterest + olderDebtTotal + otherDebtTotal;
  bool get hasOlderDebt => olderDebtTotal > Decimal.zero;
  bool get hasOtherDebt => otherDebtTotal > Decimal.zero;

  ComplexCollectionSummary copyWith({
    Decimal? totalExpected,
    Decimal? totalCollected,
    Decimal? totalOverdueWithInterest,
    Decimal? totalAdvanceBalance,
    Decimal? olderDebtTotal,
    Decimal? otherDebtTotal,
    int? paidUnitsCount,
    int? overdueUnitsCount,
    int? unpaidUnitsCount,
    int? totalDebtUnitsCount,
    int? totalUnitsCount,
  }) {
    return ComplexCollectionSummary(
      totalExpected: totalExpected ?? this.totalExpected,
      totalCollected: totalCollected ?? this.totalCollected,
      totalOverdueWithInterest:
          totalOverdueWithInterest ?? this.totalOverdueWithInterest,
      totalAdvanceBalance: totalAdvanceBalance ?? this.totalAdvanceBalance,
      olderDebtTotal: olderDebtTotal ?? this.olderDebtTotal,
      otherDebtTotal: otherDebtTotal ?? this.otherDebtTotal,
      paidUnitsCount: paidUnitsCount ?? this.paidUnitsCount,
      overdueUnitsCount: overdueUnitsCount ?? this.overdueUnitsCount,
      unpaidUnitsCount: unpaidUnitsCount ?? this.unpaidUnitsCount,
      totalDebtUnitsCount: totalDebtUnitsCount ?? this.totalDebtUnitsCount,
      totalUnitsCount: totalUnitsCount ?? this.totalUnitsCount,
    );
  }
}

class OpenFlatDebtor {
  final String debtorType;
  final int? personId;
  final String name;
  final Decimal amount;
  final Decimal? overdueAmount;
  final List<String> dueIds;

  const OpenFlatDebtor({
    required this.debtorType,
    required this.personId,
    required this.name,
    required this.amount,
    this.overdueAmount,
    this.dueIds = const [],
  });
}

class FlatPaymentStatus {
  final String id;
  final String block;
  final int unitNo;
  final String residentName;

  /// The flat already has an owner on record; [ownerName] may still be empty.
  final bool hasOwner;
  final String ownerName;
  final Decimal amountDue;
  final Decimal billedAmount;
  final Decimal collectedAmount;
  final Decimal advanceBalance;

  /// Unpaid debt from periods before the one this row describes.
  final Decimal olderDebt;
  final int daysOverdue;
  final bool isPaid;
  final String? paidDateStr;
  final String? houseType;
  final String? virtualIban;
  final List<String> registeredPayerNames;
  final Map<String, List<String>> collectableDueIds;

  /// Open balances across all periods, grouped by debtor role.
  final Map<String, Decimal> openDebtsByRole;
  final List<String> openDebtorNames;
  final List<OpenFlatDebtor> openDebtors;

  /// Debtor roles (`OWNER`, `TENANT`) with overdue debt in any period.
  final List<String> overdueDebtorTypes;

  FlatPaymentStatus({
    required this.id,
    required this.block,
    required this.unitNo,
    required this.residentName,
    this.hasOwner = false,
    this.ownerName = '',
    required this.amountDue,
    Decimal? billedAmount,
    Decimal? collectedAmount,
    Decimal? advanceBalance,
    Decimal? olderDebt,
    required this.daysOverdue,
    required this.isPaid,
    this.paidDateStr,
    this.houseType,
    this.virtualIban,
    this.registeredPayerNames = const [],
    this.collectableDueIds = const {},
    this.overdueDebtorTypes = const [],
    this.openDebtsByRole = const {},
    this.openDebtorNames = const [],
    this.openDebtors = const [],
  }) : billedAmount = billedAmount ?? Decimal.zero,
       collectedAmount = collectedAmount ?? Decimal.zero,
       advanceBalance = advanceBalance ?? Decimal.zero,
       olderDebt = olderDebt ?? Decimal.zero;

  Decimal get totalOpenDebt =>
      openDebtsByRole.values.fold(Decimal.zero, (sum, value) => sum + value);
  bool get hasOpenDebt => openDebtsByRole.isNotEmpty
      ? totalOpenDebt > Decimal.zero
      : !isPaid || hasOlderDebt;
  String get debtorLabel =>
      openDebtorNames.isEmpty ? residentLabel : openDebtorNames.join(' · ');

  bool get hasOlderDebt => olderDebt > Decimal.zero;

  /// Nothing is owed in any period. A charge outside the selected and earlier
  /// periods (a capital instalment) is only visible in [openDebtsByRole].
  bool get isDebtFree =>
      isPaid && !hasOlderDebt && totalOpenDebt <= Decimal.zero;

  bool get isOverdue =>
      (!isPaid && daysOverdue > 0) ||
      hasOlderDebt ||
      overdueDebtorTypes.isNotEmpty;

  /// Everything the unit still owes.
  Decimal get openAmount => openDebtsByRole.isNotEmpty
      ? totalOpenDebt
      : (isPaid ? Decimal.zero : amountDue) + olderDebt;

  /// Open debt that neither the selected period nor [olderDebt] accounts for.
  Decimal get otherOpenDebt {
    final other =
        openAmount - (isPaid ? Decimal.zero : amountDue) - olderDebt;
    return other > Decimal.zero ? other : Decimal.zero;
  }

  bool get hasResident => residentName.trim().isNotEmpty;

  /// [residentName], or the empty state for a unit nobody is registered in.
  String get residentLabel => hasResident ? residentName : 'Kayıtlı sakin yok';

  bool get hasAdvanceBalance => advanceBalance > Decimal.zero;

  String get shortLabel {
    final match = RegExp(r'[a-zA-Z0-9]').firstMatch(block);
    final letter = match != null
        ? block.substring(match.start, match.end).toUpperCase()
        : (block.isNotEmpty ? block[0].toUpperCase() : 'A');
    return '$letter$unitNo';
  }

  String get flatDesc => unitLabel(block, unitNo);

  FlatPaymentStatus copyWith({
    String? id,
    String? block,
    int? unitNo,
    String? residentName,
    Decimal? amountDue,
    Decimal? billedAmount,
    Decimal? collectedAmount,
    Decimal? advanceBalance,
    Decimal? olderDebt,
    int? daysOverdue,
    bool? isPaid,
    String? paidDateStr,
    String? houseType,
    String? virtualIban,
    List<String>? registeredPayerNames,
  }) {
    return FlatPaymentStatus(
      id: id ?? this.id,
      block: block ?? this.block,
      unitNo: unitNo ?? this.unitNo,
      residentName: residentName ?? this.residentName,
      hasOwner: hasOwner,
      ownerName: ownerName,
      amountDue: amountDue ?? this.amountDue,
      billedAmount: billedAmount ?? this.billedAmount,
      collectedAmount: collectedAmount ?? this.collectedAmount,
      advanceBalance: advanceBalance ?? this.advanceBalance,
      olderDebt: olderDebt ?? this.olderDebt,
      daysOverdue: daysOverdue ?? this.daysOverdue,
      isPaid: isPaid ?? this.isPaid,
      paidDateStr: paidDateStr ?? this.paidDateStr,
      houseType: houseType ?? this.houseType,
      virtualIban: virtualIban ?? this.virtualIban,
      registeredPayerNames: registeredPayerNames ?? this.registeredPayerNames,
      collectableDueIds: collectableDueIds,
      overdueDebtorTypes: overdueDebtorTypes,
      openDebtsByRole: openDebtsByRole,
      openDebtorNames: openDebtorNames,
      openDebtors: openDebtors,
    );
  }
}

class HouseTypeTariff {
  final String id;
  final String siteId;
  final String typeName;
  final Decimal duesAmount;
  final String? description;

  HouseTypeTariff({
    required this.id,
    required this.siteId,
    required this.typeName,
    required this.duesAmount,
    this.description,
  });

  factory HouseTypeTariff.fromJson(Map<String, dynamic> json) {
    return HouseTypeTariff(
      id: json['id']?.toString() ?? '',
      siteId: json['site_id']?.toString() ?? '',
      typeName: json['type_name']?.toString() ?? '',
      duesAmount: readDecimal(json, 'dues_amount'),
      description: json['description'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'site_id': siteId,
      'type_name': typeName,
      'dues_amount': duesAmount.toString(),
      'description': description,
    };
  }
}
