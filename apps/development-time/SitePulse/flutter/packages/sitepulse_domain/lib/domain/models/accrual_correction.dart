import 'package:decimal/decimal.dart';

import '../formatting/json_decimal.dart';

/// Supported accrual correction kinds (STORY-07-11 & EC-6).
enum AccrualCorrectionKind {
  cancel,
  reissue,
  splitReissue,
  creditNote,
  responsibilityTransfer;

  String get apiValue => switch (this) {
    AccrualCorrectionKind.cancel => 'CANCEL',
    AccrualCorrectionKind.reissue => 'REISSUE',
    AccrualCorrectionKind.splitReissue => 'SPLIT_REISSUE',
    AccrualCorrectionKind.creditNote => 'CREDIT_NOTE',
    AccrualCorrectionKind.responsibilityTransfer => 'RESPONSIBILITY_TRANSFER',
  };

  String get labelTr => switch (this) {
    AccrualCorrectionKind.cancel => 'İptal',
    AccrualCorrectionKind.reissue => 'İptal ve Yeniden Düzenleme',
    AccrualCorrectionKind.splitReissue => 'Günlere bölerek yeniden düzenle',
    AccrualCorrectionKind.creditNote => 'Alacak Dekontu',
    AccrualCorrectionKind.responsibilityTransfer => 'Sorumluluk Devri',
  };

  bool get usesReplacementShares =>
      this == AccrualCorrectionKind.splitReissue ||
      this == AccrualCorrectionKind.responsibilityTransfer;

  bool get requiresScalarAmount =>
      this == AccrualCorrectionKind.reissue ||
      this == AccrualCorrectionKind.creditNote;

  static AccrualCorrectionKind? tryParse(String raw) => switch (raw
      .trim()
      .toUpperCase()) {
    'CANCEL' => AccrualCorrectionKind.cancel,
    'REISSUE' => AccrualCorrectionKind.reissue,
    'SPLIT_REISSUE' => AccrualCorrectionKind.splitReissue,
    'CREDIT_NOTE' => AccrualCorrectionKind.creditNote,
    'RESPONSIBILITY_TRANSFER' => AccrualCorrectionKind.responsibilityTransfer,
    _ => null,
  };
}

/// One replacement liability share for `SPLIT_REISSUE` or `RESPONSIBILITY_TRANSFER`.
class CorrectionReplacementShare {
  final String debtorType;
  final Decimal amount;
  final int? liablePersonId;
  final DateTime? dueDate;

  const CorrectionReplacementShare({
    required this.debtorType,
    required this.amount,
    this.liablePersonId,
    this.dueDate,
  });

  factory CorrectionReplacementShare.fromJson(Map<String, dynamic> json) =>
      CorrectionReplacementShare(
        debtorType: json['debtor_type']?.toString() ?? 'OWNER',
        amount: readDecimal(json, 'amount'),
        liablePersonId: (json['liable_person_id'] as num?)?.toInt(),
        dueDate: json['due_date'] == null
            ? null
            : DateTime.tryParse(json['due_date'].toString()),
      );

  Map<String, dynamic> toJson() => {
    'debtor_type': debtorType,
    'amount': amount.toStringAsFixed(2),
    if (liablePersonId != null) 'liable_person_id': liablePersonId,
    if (dueDate != null) 'due_date': _formatDateOnly(dueDate!),
  };
}

/// One debt an approved correction created.
class CorrectionNewDebt {
  final String debtorType;

  /// Empty when no person is on record.
  final String debtorName;
  final Decimal amount;

  /// Late fee left on the replacement debt at approval.
  final Decimal lateFee;

  CorrectionNewDebt({
    required this.debtorType,
    required this.debtorName,
    required this.amount,
    Decimal? lateFee,
  }) : lateFee = lateFee ?? Decimal.zero;

  factory CorrectionNewDebt.fromJson(Map<String, dynamic> json) =>
      CorrectionNewDebt(
        debtorType: json['debtor_type']?.toString() ?? 'OWNER',
        debtorName: json['debtor_name']?.toString() ?? '',
        amount: readDecimal(json, 'amount'),
        lateFee: readDecimal(json, 'late_fee'),
      );
}

/// Recorded accrual correction request and decision outcome.
class AccrualCorrection {
  final int id;
  final String siteId;
  final String unitId;
  final String dueId;
  final String period;
  final String debtorType;
  final String kind;
  final Decimal amount;
  final DateTime? newDueDate;
  final String? newDebtorType;
  final String reason;
  final String requestedBy;
  final DateTime? requestedAt;
  final String status;
  final String? decidedBy;
  final DateTime? decidedAt;
  final String? decisionNote;
  final Decimal? principalBefore;
  final Decimal? penaltyBefore;
  final Decimal? paidBefore;
  final Decimal? penaltyReversed;
  final Decimal? advanceCredited;
  final String? replacementDueId;
  final List<CorrectionReplacementShare> replacementShares;
  final List<String> replacementDueIds;

  /// The person behind each replacement share, in the same order.
  final List<String> shareNames;
  final List<CorrectionNewDebt> newDebts;
  final Decimal? remainingPrincipal;
  final Decimal? advanceCreditEstimate;
  final Decimal? penaltyReversedEstimate;
  final bool selfApproved;
  final String unitLabel;
  final String debtorName;

  /// True when the caller made this request.
  final bool isOwnRequest;

  /// False on the caller's own request unless the sole-manager exception applies.
  final bool callerCanApprove;

  /// Who may decide a pending request, from the site roster and permissions.
  final String approverLabel;

  const AccrualCorrection({
    required this.id,
    required this.siteId,
    required this.unitId,
    required this.dueId,
    required this.period,
    required this.debtorType,
    required this.kind,
    required this.amount,
    this.newDueDate,
    this.newDebtorType,
    required this.reason,
    required this.requestedBy,
    this.requestedAt,
    required this.status,
    this.decidedBy,
    this.decidedAt,
    this.decisionNote,
    this.principalBefore,
    this.penaltyBefore,
    this.paidBefore,
    this.penaltyReversed,
    this.advanceCredited,
    this.replacementDueId,
    this.replacementShares = const [],
    this.replacementDueIds = const [],
    this.shareNames = const [],
    this.newDebts = const [],
    this.remainingPrincipal,
    this.advanceCreditEstimate,
    this.penaltyReversedEstimate,
    this.selfApproved = false,
    this.isOwnRequest = false,
    this.unitLabel = '',
    this.debtorName = '',
    this.callerCanApprove = true,
    this.approverLabel = 'site yöneticisi veya muhasebeci',
  });

  bool get isPending => status == 'PENDING';
  bool get isApproved => status == 'APPROVED';
  bool get isRejected => status == 'REJECTED';

  AccrualCorrectionKind? get parsedKind => AccrualCorrectionKind.tryParse(kind);

  String get kindLabelTr => parsedKind?.labelTr ?? kind;

  String get statusLabelTr => switch (status) {
    'PENDING' => 'Onay Bekliyor',
    'APPROVED' => 'Onaylandı',
    'REJECTED' => 'Reddedildi',
    _ => status,
  };

  factory AccrualCorrection.fromJson(Map<String, dynamic> json) {
    final sharesRaw =
        json['replacement_shares'] as List<dynamic>? ?? const <dynamic>[];
    final replacementIdsRaw =
        json['replacement_due_ids'] as List<dynamic>? ?? const <dynamic>[];
    return AccrualCorrection(
      id: (json['id'] as num?)?.toInt() ?? 0,
      siteId: json['site_id']?.toString() ?? '',
      unitId: json['unit_id']?.toString() ?? '',
      dueId: json['due_id']?.toString() ?? '',
      period: json['period']?.toString() ?? '',
      debtorType: json['debtor_type']?.toString() ?? 'OWNER',
      kind: json['kind']?.toString() ?? '',
      amount: readDecimal(json, 'amount'),
      newDueDate: _parseDate(json['new_due_date']),
      newDebtorType: json['new_debtor_type']?.toString(),
      reason: json['reason']?.toString() ?? '',
      requestedBy: json['requested_by']?.toString() ?? '',
      requestedAt: _parseDate(json['requested_at']),
      status: json['status']?.toString() ?? 'PENDING',
      decidedBy: json['decided_by']?.toString(),
      decidedAt: _parseDate(json['decided_at']),
      decisionNote: json['decision_note']?.toString(),
      principalBefore: readDecimalOrNull(json, 'principal_before'),
      penaltyBefore: readDecimalOrNull(json, 'penalty_before'),
      paidBefore: readDecimalOrNull(json, 'paid_before'),
      penaltyReversed: readDecimalOrNull(json, 'penalty_reversed'),
      advanceCredited: readDecimalOrNull(json, 'advance_credited'),
      replacementDueId: json['replacement_due_id']?.toString(),
      replacementShares: sharesRaw
          .whereType<Map<String, dynamic>>()
          .map(CorrectionReplacementShare.fromJson)
          .toList(),
      replacementDueIds: replacementIdsRaw.map((e) => e.toString()).toList(),
      shareNames: (json['share_names'] as List<dynamic>? ?? const <dynamic>[])
          .map((e) => e.toString())
          .toList(),
      newDebts: (json['new_debts'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(CorrectionNewDebt.fromJson)
          .toList(),
      remainingPrincipal: readDecimalOrNull(json, 'remaining_principal'),
      advanceCreditEstimate: readDecimalOrNull(json, 'advance_credit_estimate'),
      penaltyReversedEstimate: readDecimalOrNull(
        json,
        'penalty_reversed_estimate',
      ),
      selfApproved: json['self_approved'] == true,
      isOwnRequest: json['is_own_request'] == true,
      unitLabel: json['unit_label']?.toString() ?? '',
      debtorName: json['debtor_name']?.toString() ?? '',
      callerCanApprove: json['caller_can_approve'] != false,
      approverLabel: (json['approver_label']?.toString() ?? '').trim().isEmpty
          ? 'site yöneticisi veya muhasebeci'
          : json['approver_label'].toString(),
    );
  }
}

/// Request payload for `POST /api/v1/accrual-corrections`.
class RequestAccrualCorrectionInput {
  final String dueId;
  final AccrualCorrectionKind kind;
  final Decimal? amount;
  final DateTime? dueDate;
  final String? debtorType;
  final List<CorrectionReplacementShare> replacementShares;
  final String reason;

  const RequestAccrualCorrectionInput({
    required this.dueId,
    required this.kind,
    this.amount,
    this.dueDate,
    this.debtorType,
    this.replacementShares = const [],
    required this.reason,
  });

  Map<String, dynamic> toJson() => {
    'due_id': dueId.trim(),
    'kind': kind.apiValue,
    if (amount != null) 'amount': amount!.toStringAsFixed(2),
    if (dueDate != null) 'due_date': _formatDateOnly(dueDate!),
    if (debtorType != null && debtorType!.isNotEmpty) 'debtor_type': debtorType,
    if (replacementShares.isNotEmpty)
      'replacement_shares': replacementShares.map((s) => s.toJson()).toList(),
    'reason': reason.trim(),
  };
}

/// Request payload for `POST /api/v1/billing-periods/{id}/bulk-tariff-correction`.
class BulkTariffCorrectionInput {
  final String? houseType;
  final Decimal? newAmount;
  final String reason;

  /// Ask for the affected liabilities without creating any request.
  final bool dryRun;

  const BulkTariffCorrectionInput({
    this.houseType,
    this.newAmount,
    required this.reason,
    this.dryRun = false,
  });

  Map<String, dynamic> toJson() => {
    if (houseType != null && houseType!.trim().isNotEmpty)
      'house_type': houseType!.trim(),
    if (newAmount != null) 'new_amount': newAmount!.toStringAsFixed(2),
    'reason': reason.trim(),
    if (dryRun) 'dry_run': true,
  };
}

/// One liability a bulk tariff correction would change.
class BulkTariffPreviewItem {
  final String unitLabel;
  final Decimal currentAmount;
  final Decimal newAmount;
  final Decimal advanceAmount;

  const BulkTariffPreviewItem({
    required this.unitLabel,
    required this.currentAmount,
    required this.newAmount,
    required this.advanceAmount,
  });

  factory BulkTariffPreviewItem.fromJson(Map<String, dynamic> json) =>
      BulkTariffPreviewItem(
        unitLabel: json['unit_label']?.toString() ?? '',
        currentAmount: readDecimal(json, 'current_amount'),
        newAmount: readDecimal(json, 'new_amount'),
        advanceAmount: readDecimal(json, 'advance_amount'),
      );
}

/// Liability skipped during an EC-6 bulk tariff correction batch.
class BulkTariffSkippedItem {
  final String dueId;
  final String unitLabel;
  final String reason;

  const BulkTariffSkippedItem({
    required this.dueId,
    this.unitLabel = '',
    required this.reason,
  });

  factory BulkTariffSkippedItem.fromJson(Map<String, dynamic> json) =>
      BulkTariffSkippedItem(
        dueId: json['due_id']?.toString() ?? '',
        unitLabel: json['unit_label']?.toString() ?? '',
        reason: json['reason']?.toString() ?? '',
      );
}

/// Batch summary returned by `POST /api/v1/billing-periods/{id}/bulk-tariff-correction`.
class BulkTariffCorrectionResult {
  final String periodKey;
  final int createdCount;
  final int skippedCount;
  final List<AccrualCorrection> corrections;
  final List<BulkTariffSkippedItem> skipped;

  /// Filled for a dry run only.
  final List<BulkTariffPreviewItem> preview;

  const BulkTariffCorrectionResult({
    required this.periodKey,
    required this.createdCount,
    required this.skippedCount,
    required this.corrections,
    required this.skipped,
    this.preview = const [],
  });

  factory BulkTariffCorrectionResult.fromJson(Map<String, dynamic> json) {
    final correctionsRaw =
        json['corrections'] as List<dynamic>? ?? const <dynamic>[];
    final skippedRaw = json['skipped'] as List<dynamic>? ?? const <dynamic>[];
    return BulkTariffCorrectionResult(
      periodKey: json['period_key']?.toString() ?? '',
      createdCount: (json['created_count'] as num?)?.toInt() ?? 0,
      skippedCount: (json['skipped_count'] as num?)?.toInt() ?? 0,
      corrections: correctionsRaw
          .whereType<Map<String, dynamic>>()
          .map(AccrualCorrection.fromJson)
          .toList(),
      skipped: skippedRaw
          .whereType<Map<String, dynamic>>()
          .map(BulkTariffSkippedItem.fromJson)
          .toList(),
      preview: (json['preview'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(BulkTariffPreviewItem.fromJson)
          .toList(),
    );
  }
}

DateTime? _parseDate(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString());

String _formatDateOnly(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}
