part of 'dues_models.dart';

class DuesPeriodItem {
  final String id;
  final String siteId;
  final String periodName;
  final DateTime dueDate;
  final String status;
  final String reviewStatus;
  final DateTime? createdAt;
  final int accruedUnitsCount;

  /// CL-3: an accountant is assigned, so the site manager cannot close.
  final bool accountantCloses;
  final int totalUnitsCount;
  final int skippedUnitsCount;

  /// Units without an occupant that month and without an accrual.
  final int vacantUnaccruedUnitsCount;

  const DuesPeriodItem({
    required this.id,
    required this.siteId,
    required this.periodName,
    required this.dueDate,
    this.status = 'ACTIVE',
    this.reviewStatus = 'AWAITING_REVIEW',
    this.createdAt,
    this.accruedUnitsCount = 0,
    this.accountantCloses = false,
    this.totalUnitsCount = 0,
    this.skippedUnitsCount = 0,
    this.vacantUnaccruedUnitsCount = 0,
  });

  DuesPeriodStatus get periodStatus => DuesPeriodStatus.fromCode(status);
  bool get isActive =>
      periodStatus == DuesPeriodStatus.active ||
      periodStatus == DuesPeriodStatus.reopened;
  bool get isFullyAccrued =>
      totalUnitsCount > 0 &&
      accruedUnitsCount > 0 &&
      accruedUnitsCount + skippedUnitsCount >= totalUnitsCount;
  bool get hasNoChargeableUnits =>
      totalUnitsCount > 0 && skippedUnitsCount >= totalUnitsCount;
  bool get isPartiallyAccrued => accruedUnitsCount > 0 && !isFullyAccrued;
  bool get canAccrue =>
      (periodStatus == DuesPeriodStatus.draft || isActive) &&
      !isFullyAccrued &&
      !hasNoChargeableUnits;
  String get accrualActionLabel {
    if (periodStatus == DuesPeriodStatus.closed ||
        periodStatus == DuesPeriodStatus.locked) {
      return 'Dönem kapalı';
    }
    if (periodStatus == DuesPeriodStatus.unknown) return 'Durum bilinmiyor';
    if (isFullyAccrued) return 'Tüm daireler tahakkuk edildi';
    if (hasNoChargeableUnits) return 'Tahakkuk yapılamadı';
    if (onlyVacantUnaccrued) return 'Boş daireleri tahakkuk et';
    if (isPartiallyAccrued) return 'Eksik tahakkuku tamamla';
    return 'Tahakkuk et';
  }

  /// The only units still without an accrual have no occupant.
  bool get onlyVacantUnaccrued =>
      vacantUnaccruedUnitsCount > 0 &&
      accruedUnitsCount > 0 &&
      accruedUnitsCount + skippedUnitsCount + vacantUnaccruedUnitsCount >=
          totalUnitsCount;

  String get accrualProgressLabel {
    if (onlyVacantUnaccrued) {
      return 'Aktif daireler tahakkuk edildi · $accruedUnitsCount/${totalUnitsCount - skippedUnitsCount - vacantUnaccruedUnitsCount} aktif daire · $vacantUnaccruedUnitsCount boş daire tahakkuksuz${_skippedLabel}';
    }
    if (hasNoChargeableUnits) {
      return 'Tahakkuk yapılamadı · $skippedUnitsCount daire atlandı';
    }
    if (isFullyAccrued) {
      return 'Tahakkuk edildi · $accruedUnitsCount/$totalUnitsCount daire${_skippedLabel}';
    }
    if (isPartiallyAccrued) {
      return 'Kısmi tahakkuk · $accruedUnitsCount/$totalUnitsCount daire${_skippedLabel}';
    }
    return 'Henüz tahakkuk yok';
  }

  String get _skippedLabel =>
      skippedUnitsCount > 0 ? ' · $skippedUnitsCount daire atlandı' : '';

  factory DuesPeriodItem.fromJson(Map<String, dynamic> json) {
    return DuesPeriodItem(
      id: json['id']?.toString() ?? '',
      siteId: json['site_id']?.toString() ?? '',
      periodName: json['period_name']?.toString() ?? '',
      dueDate: json['due_date'] != null
          ? DateTime.tryParse(json['due_date'].toString()) ?? DateTime.now()
          : DateTime.now(),
      status: json['status']?.toString() ?? 'ACTIVE',
      reviewStatus: json['review_status']?.toString() ?? 'AWAITING_REVIEW',
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      accruedUnitsCount:
          int.tryParse(json['accrued_units_count']?.toString() ?? '') ?? 0,
      totalUnitsCount:
          int.tryParse(json['total_units_count']?.toString() ?? '') ?? 0,
      skippedUnitsCount:
          int.tryParse(json['skipped_units_count']?.toString() ?? '') ?? 0,
      vacantUnaccruedUnitsCount:
          int.tryParse(
            json['vacant_unaccrued_units_count']?.toString() ?? '',
          ) ??
          0,
      accountantCloses: json['accountant_closes'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'site_id': siteId,
    'period_name': periodName,
    'due_date': dueDate.toIso8601String().split('T').first,
    'status': status,
    'review_status': reviewStatus,
    'skipped_units_count': skippedUnitsCount,
    'vacant_unaccrued_units_count': vacantUnaccruedUnitsCount,
    'accountant_closes': accountantCloses,
  };
}

/// Live accrued / collected / outstanding figures of a billing period, as
/// returned by `GET /api/v1/dues/periods/{id}/summary`.
class DuesPeriodSummary {
  final String periodId;
  final Decimal accrued;
  final Decimal collected;
  final Decimal outstanding;

  /// Number of units that still owe a positive balance for the period.
  final int unitsOwing;

  const DuesPeriodSummary({
    required this.periodId,
    required this.accrued,
    required this.collected,
    required this.outstanding,
    required this.unitsOwing,
  });

  factory DuesPeriodSummary.fromJson(Map<String, dynamic> json) {
    final perUnit = json['per_unit'];
    final owing = perUnit is List
        ? perUnit
              .whereType<Map>()
              .where((row) => readDecimal(row, 'outstanding') > Decimal.zero)
              .length
        : 0;
    return DuesPeriodSummary(
      periodId: (json['period_id'] ?? '').toString(),
      accrued: readDecimal(json, 'accrued'),
      collected: readDecimal(json, 'collected'),
      outstanding: readDecimal(json, 'outstanding'),
      unitsOwing: owing,
    );
  }
}

/// Live collection figures of a billing period, as returned by
/// `GET /api/v1/dues/periods/{id}/collection`. They keep moving after a period
/// is closed; the close snapshot itself never changes.
/// The latest finding an auditor raised on a period.
class PeriodFinding {
  final String comment;
  final String authorName;
  final DateTime recordedAt;

  const PeriodFinding({
    required this.comment,
    required this.authorName,
    required this.recordedAt,
  });

  factory PeriodFinding.fromJson(Map<String, dynamic> json) => PeriodFinding(
    comment: (json['comment'] ?? '').toString(),
    authorName: (json['author_name'] ?? '').toString(),
    recordedAt: DateTime.parse(json['recorded_at'] as String),
  );
}

/// One unit's billed, paid and open amounts of a period.
class PeriodUnitCollection {
  final String unitLabel;
  final Decimal accrued;
  final Decimal collected;
  final Decimal outstanding;

  const PeriodUnitCollection({
    required this.unitLabel,
    required this.accrued,
    required this.collected,
    required this.outstanding,
  });

  factory PeriodUnitCollection.fromJson(Map<String, dynamic> json) =>
      PeriodUnitCollection(
        unitLabel: (json['unit_label'] ?? '').toString(),
        accrued: readDecimal(json, 'accrued'),
        collected: readDecimal(json, 'collected'),
        outstanding: readDecimal(json, 'outstanding'),
      );
}

class DuesPeriodCollection {
  final String periodId;
  final Decimal accrued;
  final Decimal collectedByClose;
  final Decimal collectedAfterClose;
  final Decimal lateFeesAfterClose;
  final Decimal correctionsAfterClose;
  final Decimal currentOutstanding;
  final int unitsOwing;

  /// Share of the accrued amount collected so far, in percent.
  final Decimal collectedPercent;

  const DuesPeriodCollection({
    required this.periodId,
    required this.accrued,
    required this.collectedByClose,
    required this.collectedAfterClose,
    required this.lateFeesAfterClose,
    required this.correctionsAfterClose,
    required this.currentOutstanding,
    required this.unitsOwing,
    required this.collectedPercent,
    this.accruedLateFees,
    this.finding,
    this.perUnit = const [],
  });

  final List<PeriodUnitCollection> perUnit;

  /// Late fees inside [accrued]; null or zero when there is no split to show.
  final Decimal? accruedLateFees;

  final PeriodFinding? finding;

  factory DuesPeriodCollection.fromJson(Map<String, dynamic> json) =>
      DuesPeriodCollection(
        periodId: (json['period_id'] ?? '').toString(),
        accrued: readDecimal(json, 'accrued'),
        collectedByClose: readDecimal(json, 'collected_by_close'),
        collectedAfterClose: readDecimal(json, 'collected_after_close'),
        lateFeesAfterClose: readDecimal(json, 'late_fees_after_close'),
        correctionsAfterClose: readDecimal(json, 'corrections_after_close'),
        currentOutstanding: readDecimal(json, 'current_outstanding'),
        unitsOwing: (json['units_owing'] as num?)?.toInt() ?? 0,
        collectedPercent: readDecimal(json, 'collected_percent'),
        accruedLateFees: readDecimalOrNull(json, 'accrued_late_fees'),
        finding: json['finding'] == null
            ? null
            : PeriodFinding.fromJson(json['finding'] as Map<String, dynamic>),
        perUnit: [
          for (final row in json['per_unit'] as List<dynamic>? ?? const [])
            PeriodUnitCollection.fromJson(row as Map<String, dynamic>),
        ],
      );
}

class CloseCheckResult {
  final String checkId;
  final String severity;
  final String status;
  final String message;
  final bool reasonRequired;

  /// The bank accounts a failed YC3 is about.
  final List<String> accounts;

  const CloseCheckResult({
    required this.checkId,
    required this.severity,
    required this.status,
    required this.message,
    required this.reasonRequired,
    this.accounts = const [],
  });

  factory CloseCheckResult.fromJson(Map<String, dynamic> json) =>
      CloseCheckResult(
        checkId: json['check_id'] as String? ?? '',
        severity: json['severity'] as String? ?? 'BLOCKING',
        status: json['status'] as String? ?? 'BLOCKED',
        message: json['message'] as String? ?? '',
        reasonRequired: json['reason_required'] as bool? ?? false,
        accounts: (json['accounts'] as List<dynamic>? ?? const [])
            .cast<String>(),
      );

  bool get isBlocked => status == 'BLOCKED';
  bool get needsReason => status == 'WARNING' && reasonRequired;
}

class CloseEvaluation {
  final String periodId;
  final String periodKey;
  final bool canClose;
  final List<CloseCheckResult> checks;

  const CloseEvaluation({
    required this.periodId,
    required this.periodKey,
    required this.canClose,
    required this.checks,
  });

  factory CloseEvaluation.fromJson(Map<String, dynamic> json) =>
      CloseEvaluation(
        periodId: json['period_id'] as String? ?? '',
        periodKey: json['period_key'] as String? ?? '',
        canClose: json['can_close'] as bool? ?? false,
        checks: (json['checks'] as List<dynamic>? ?? const [])
            .map(
              (row) => CloseCheckResult.fromJson(row as Map<String, dynamic>),
            )
            .toList(),
      );
}

class AcceptedCloseWarning {
  final String periodId;
  final String checkId;
  final String reason;

  const AcceptedCloseWarning({
    required this.periodId,
    required this.checkId,
    required this.reason,
  });

  Map<String, String> toJson() => {
    'period_id': periodId,
    'check_id': checkId,
    'reason': reason,
  };
}

class BillingPeriodClosePolicy {
  final bool autoCloseEnabled;
  final int autoCloseDay;
  final int maxOpenPeriods;
  final int auditorReviewIntervalMonths;

  const BillingPeriodClosePolicy({
    required this.autoCloseEnabled,
    required this.autoCloseDay,
    required this.maxOpenPeriods,
    this.auditorReviewIntervalMonths = 3,
  });

  factory BillingPeriodClosePolicy.fromJson(Map<String, dynamic> json) =>
      BillingPeriodClosePolicy(
        autoCloseEnabled: json['auto_close_enabled'] == true,
        autoCloseDay: (json['auto_close_day'] as num?)?.toInt() ?? 10,
        maxOpenPeriods: (json['max_open_periods'] as num?)?.toInt() ?? 2,
        auditorReviewIntervalMonths:
            (json['auditor_review_interval_months'] as num?)?.toInt() ?? 3,
      );

  Map<String, dynamic> toJson() => {
    'auto_close_enabled': autoCloseEnabled,
    'auto_close_day': autoCloseDay,
    'max_open_periods': maxOpenPeriods,
    'auditor_review_interval_months': auditorReviewIntervalMonths,
  };

  BillingPeriodClosePolicy copyWith({
    bool? autoCloseEnabled,
    int? autoCloseDay,
    int? maxOpenPeriods,
    int? auditorReviewIntervalMonths,
  }) => BillingPeriodClosePolicy(
    autoCloseEnabled: autoCloseEnabled ?? this.autoCloseEnabled,
    autoCloseDay: autoCloseDay ?? this.autoCloseDay,
    maxOpenPeriods: maxOpenPeriods ?? this.maxOpenPeriods,
    auditorReviewIntervalMonths:
        auditorReviewIntervalMonths ?? this.auditorReviewIntervalMonths,
  );
}

/// Simple or standard site mode (SM-1) and what it means for this viewer.
class SiteModeStatus {
  const SiteModeStatus({
    required this.isSimple,
    this.hasAccountant = false,
    this.autoCloseEnabled = false,
    this.periodTaskDue = true,
    this.canSwitch = false,
  });

  final bool isSimple;
  final bool hasAccountant;
  final bool autoCloseEnabled;

  /// False only while a simple-mode site waits for its automatic close (FB-1).
  final bool periodTaskDue;
  final bool canSwitch;

  factory SiteModeStatus.fromJson(Map<String, dynamic> json) => SiteModeStatus(
    isSimple: json['mode'] == 'SIMPLE',
    hasAccountant: json['has_accountant'] == true,
    autoCloseEnabled: json['auto_close_enabled'] == true,
    periodTaskDue: json['period_task_due'] != false,
    canSwitch: json['can_switch'] == true,
  );
}

DuesPeriodItem? findDuesPeriod(
  Iterable<DuesPeriodItem> periods,
  String periodName,
) {
  for (final period in periods) {
    if (period.periodName == periodName) return period;
  }
  return null;
}

bool canAccrueDuesPeriod(Iterable<DuesPeriodItem> periods, String periodName) =>
    findDuesPeriod(periods, periodName)?.canAccrue ?? true;

String duesPeriodAccrualActionLabel(
  Iterable<DuesPeriodItem> periods,
  String periodName,
) => findDuesPeriod(periods, periodName)?.accrualActionLabel ?? 'Tahakkuk et';

class AllocationBreakdownItemDto {
  final String? dueId;
  final String period;
  final String expenseType;
  final Decimal principalPaid;
  final Decimal penaltyPaid;

  const AllocationBreakdownItemDto({
    this.dueId,
    required this.period,
    required this.expenseType,
    required this.principalPaid,
    required this.penaltyPaid,
  });

  ExpenseType get type => ExpenseType.fromCode(expenseType);

  factory AllocationBreakdownItemDto.fromJson(Map<String, dynamic> json) {
    return AllocationBreakdownItemDto(
      dueId: json['due_id']?.toString(),
      period: json['period']?.toString() ?? '',
      expenseType: json['expense_type']?.toString() ?? 'OPERATIONAL_DUES',
      principalPaid: readDecimal(json, 'principal_paid'),
      penaltyPaid: readDecimal(json, 'penalty_paid'),
    );
  }

  Map<String, dynamic> toJson() => {
    'due_id': dueId,
    'period': period,
    'expense_type': expenseType,
    'principal_paid': principalPaid.toString(),
    'penalty_paid': penaltyPaid.toString(),
  };
}

class PaymentReceiptDto {
  final int id;
  final String siteId;
  final String unitId;

  /// Block and door label of [unitId].
  final String? unitLabel;
  final String receiptNumber;
  final int sequenceNumber;
  final String payerName;
  final String payerRole;
  final String? onBehalfOfName;
  final String? onBehalfOfRole;
  final Decimal totalAmount;
  final String paymentChannel;
  final String? channelReference;
  final Decimal allocatedPrincipal;
  final Decimal allocatedPenalty;
  final Decimal allocatedAdvance;
  final List<AllocationBreakdownItemDto> allocationBreakdown;
  final bool isRentOffsetEligible;
  final String? legalStatutoryNote;
  final String verificationHash;
  final DateTime issuedAt;

  /// Bank value date, when it differs from the booking date.
  final DateTime? valueDate;
  final String? issuerTaxId;

  const PaymentReceiptDto({
    required this.id,
    required this.siteId,
    required this.unitId,
    this.unitLabel,
    required this.receiptNumber,
    required this.sequenceNumber,
    required this.payerName,
    required this.payerRole,
    this.onBehalfOfName,
    this.onBehalfOfRole,
    required this.totalAmount,
    required this.paymentChannel,
    this.channelReference,
    required this.allocatedPrincipal,
    required this.allocatedPenalty,
    required this.allocatedAdvance,
    this.allocationBreakdown = const [],
    this.isRentOffsetEligible = false,
    this.legalStatutoryNote,
    required this.verificationHash,
    required this.issuedAt,
    this.valueDate,
    this.issuerTaxId,
  });

  DebtorType get payerType => DebtorType.fromCode(payerRole);
  /// The role of the debtor named in [onBehalfOfName].
  DebtorType? get onBehalfOfType {
    if (onBehalfOfRole != null) return DebtorType.fromCode(onBehalfOfRole);
    return onBehalfOfName != null ? payerType : null;
  }

  /// The role the payer actually has on the unit. [payerRole] names the debtor
  /// whose liabilities were settled; when the receipt was paid on behalf of that
  /// same role, the payer is the unit's other party. A debtor named without a
  /// role means the payer is neither party (`null`).
  DebtorType? get payerRelation {
    if (onBehalfOfName != null && onBehalfOfRole == null) return null;
    if (onBehalfOfRole != payerRole) return payerType;
    return payerType == DebtorType.tenant
        ? DebtorType.owner
        : DebtorType.tenant;
  }

  PaymentChannel get channel => PaymentChannel.fromCode(paymentChannel);

  factory PaymentReceiptDto.fromJson(Map<String, dynamic> json) {
    var rawList = json['allocation_breakdown'];
    List<AllocationBreakdownItemDto> breakdown = [];
    if (rawList is List) {
      breakdown = rawList
          .map(
            (i) =>
                AllocationBreakdownItemDto.fromJson(i as Map<String, dynamic>),
          )
          .toList();
    }

    return PaymentReceiptDto(
      id: (json['id'] as num?)?.toInt() ?? 0,
      siteId: json['site_id']?.toString() ?? '',
      unitId: json['unit_id']?.toString() ?? '',
      unitLabel: json['unit_label']?.toString(),
      receiptNumber: json['receipt_number']?.toString() ?? '',
      sequenceNumber: (json['sequence_number'] as num?)?.toInt() ?? 0,
      payerName: json['payer_name']?.toString() ?? '',
      payerRole: json['payer_role']?.toString() ?? 'TENANT',
      onBehalfOfName: json['on_behalf_of_name']?.toString(),
      onBehalfOfRole: json['on_behalf_of_role']?.toString(),
      totalAmount: readDecimal(json, 'total_amount'),
      paymentChannel: json['payment_channel']?.toString() ?? 'MANUAL_CASH',
      channelReference: json['channel_reference']?.toString(),
      allocatedPrincipal: readDecimal(json, 'allocated_principal'),
      allocatedPenalty: readDecimal(json, 'allocated_penalty'),
      allocatedAdvance: readDecimal(json, 'allocated_advance'),
      allocationBreakdown: breakdown,
      isRentOffsetEligible: json['is_rent_offset_eligible'] == true,
      legalStatutoryNote: json['legal_statutory_note']?.toString(),
      verificationHash: json['verification_hash']?.toString() ?? '',
      issuedAt: json['issued_at'] != null
          ? DateTime.tryParse(json['issued_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      issuerTaxId: json['issuer_tax_id']?.toString(),
      valueDate: DateTime.tryParse(json['value_date']?.toString() ?? ''),
    );
  }
}

/// One open liability of the unit in a manual-payment preview.
class ManualPaymentPreviewItemDto {
  final String dueId;
  final String period;
  final String debtorType;
  final Decimal appliedPrincipal;
  final Decimal appliedPenalty;
  final Decimal remaining;

  const ManualPaymentPreviewItemDto({
    required this.dueId,
    required this.period,
    required this.debtorType,
    required this.appliedPrincipal,
    required this.appliedPenalty,
    required this.remaining,
  });

  Decimal get applied => appliedPrincipal + appliedPenalty;

  factory ManualPaymentPreviewItemDto.fromJson(Map<String, dynamic> json) =>
      ManualPaymentPreviewItemDto(
        dueId: json['due_id']?.toString() ?? '',
        period: json['period']?.toString() ?? '',
        debtorType: json['debtor_type']?.toString() ?? '',
        appliedPrincipal: readDecimal(json, 'applied_principal'),
        appliedPenalty: readDecimal(json, 'applied_penalty'),
        remaining: readDecimal(json, 'remaining'),
      );
}

/// Where a manual payment would go if it were recorded now.
class ManualPaymentPreviewDto {
  final List<ManualPaymentPreviewItemDto> items;
  final Decimal advance;

  const ManualPaymentPreviewDto({required this.items, required this.advance});

  factory ManualPaymentPreviewDto.fromJson(Map<String, dynamic> json) =>
      ManualPaymentPreviewDto(
        items: [
          for (final item in (json['items'] as List? ?? const []))
            ManualPaymentPreviewItemDto.fromJson(item as Map<String, dynamic>),
        ],
        advance: readDecimal(json, 'advance'),
      );
}

class PaymentEntryDto {
  final int id;
  final String siteId;
  final String unitId;
  final String? unitLabel;
  final String payerName;
  final String payerRole;
  final int? receiptId;
  final String? receiptNumber;
  final List<String> settledPeriods;
  final Decimal amount;
  final String paymentChannel;
  final String settlementStatus;
  final String? description;
  final String? externalReference;
  final DateTime paymentDate;
  final DateTime createdAt;

  DebtorType get payerType => DebtorType.fromCode(payerRole);
  PaymentChannel get channel => PaymentChannel.fromCode(paymentChannel);
  SettlementStatus get settlement =>
      SettlementStatus.fromCode(settlementStatus);

  const PaymentEntryDto({
    required this.id,
    required this.siteId,
    required this.unitId,
    this.unitLabel,
    required this.payerName,
    required this.payerRole,
    this.receiptId,
    this.receiptNumber,
    this.settledPeriods = const [],
    required this.amount,
    required this.paymentChannel,
    required this.settlementStatus,
    this.description,
    this.externalReference,
    required this.paymentDate,
    required this.createdAt,
  });

  factory PaymentEntryDto.fromJson(Map<String, dynamic> json) {
    return PaymentEntryDto(
      id: (json['id'] as num?)?.toInt() ?? 0,
      siteId: json['site_id']?.toString() ?? '',
      unitId: json['unit_id']?.toString() ?? '',
      unitLabel: json['unit_label']?.toString(),
      payerName: json['payer_name']?.toString() ?? '',
      payerRole: json['payer_role']?.toString() ?? 'TENANT',
      receiptId: (json['receipt_id'] as num?)?.toInt(),
      receiptNumber: json['receipt_number']?.toString(),
      settledPeriods: (json['settled_periods'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      amount: readDecimal(json, 'amount'),
      paymentChannel: json['payment_channel']?.toString() ?? 'MANUAL_CASH',
      settlementStatus: json['settlement_status']?.toString() ?? 'SETTLED',
      description: json['description']?.toString(),
      externalReference: json['external_reference']?.toString(),
      paymentDate: json['payment_date'] != null
          ? DateTime.tryParse(json['payment_date'].toString()) ?? DateTime.now()
          : DateTime.now(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}

class PaymentStreamResponseDto {
  final List<PaymentEntryDto> entries;
  final Decimal totalVolume;
  final Decimal settledVolume;
  final Decimal unmatchedVolume;
  final int totalCount;

  const PaymentStreamResponseDto({
    required this.entries,
    required this.totalVolume,
    required this.settledVolume,
    required this.unmatchedVolume,
    required this.totalCount,
  });

  factory PaymentStreamResponseDto.fromJson(Map<String, dynamic> json) {
    var rawEntries = json['entries'];
    List<PaymentEntryDto> list = [];
    if (rawEntries is List) {
      list = rawEntries
          .map((e) => PaymentEntryDto.fromJson(e as Map<String, dynamic>))
          .toList();
    }

    return PaymentStreamResponseDto(
      entries: list,
      totalVolume: readDecimal(json, 'total_volume'),
      settledVolume: readDecimal(json, 'settled_volume'),
      unmatchedVolume: readDecimal(json, 'unmatched_volume'),
      totalCount: (json['total_count'] as num?)?.toInt() ?? list.length,
    );
  }
}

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
