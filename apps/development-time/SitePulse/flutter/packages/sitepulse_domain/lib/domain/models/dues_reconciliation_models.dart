part of 'dues_models.dart';

class OccupancyHistoryItem {
  final int id;
  final int unitId;
  final int personId;
  final String personName;
  final String? personPhone;
  final String? personEmail;
  final String role;
  final String startDate;
  final String? endDate;
  final bool isActive;
  final Decimal exitBalance;
  final String? notes;
  final DateTime createdAt;

  DebtorType get debtorRole => DebtorType.fromCode(role);

  const OccupancyHistoryItem({
    required this.id,
    required this.unitId,
    required this.personId,
    required this.personName,
    this.personPhone,
    this.personEmail,
    required this.role,
    required this.startDate,
    this.endDate,
    required this.isActive,
    required this.exitBalance,
    this.notes,
    required this.createdAt,
  });

  factory OccupancyHistoryItem.fromJson(Map<String, dynamic> json) {
    return OccupancyHistoryItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      unitId: (json['unit_id'] as num?)?.toInt() ?? 0,
      personId: (json['person_id'] as num?)?.toInt() ?? 0,
      personName: json['person_name']?.toString() ?? '',
      personPhone: json['person_phone']?.toString(),
      personEmail: json['person_email']?.toString(),
      role: json['role']?.toString() ?? 'TENANT',
      startDate: json['start_date']?.toString() ?? '',
      endDate: json['end_date']?.toString(),
      isActive: json['is_active'] as bool? ?? false,
      exitBalance: readDecimal(json, 'exit_balance'),
      notes: json['notes']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  OccupancyHistoryItem copyWith({
    int? id,
    int? unitId,
    int? personId,
    String? personName,
    String? personPhone,
    String? personEmail,
    String? role,
    String? startDate,
    String? endDate,
    bool? isActive,
    Decimal? exitBalance,
    String? notes,
    DateTime? createdAt,
  }) {
    return OccupancyHistoryItem(
      id: id ?? this.id,
      unitId: unitId ?? this.unitId,
      personId: personId ?? this.personId,
      personName: personName ?? this.personName,
      personPhone: personPhone ?? this.personPhone,
      personEmail: personEmail ?? this.personEmail,
      role: role ?? this.role,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      isActive: isActive ?? this.isActive,
      exitBalance: exitBalance ?? this.exitBalance,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

class ApprovalSuccessInfo {
  final String fullName;
  final String flatDesc;
  final String email;
  final String temporaryPassword;

  const ApprovalSuccessInfo({
    required this.fullName,
    required this.flatDesc,
    required this.email,
    required this.temporaryPassword,
  });
}

// ============================================================================
// Bank Statement Ingestion & Automated Reconciliation Models (STORY-07-02)
// ============================================================================

class BankStatementParsedItem {
  final String transactionId;
  final DateTime date;
  final Decimal amount;
  final String currency;
  final String description;
  final String? senderName;
  final String? senderIban;
  final String? referenceNo;

  const BankStatementParsedItem({
    required this.transactionId,
    required this.date,
    required this.amount,
    required this.currency,
    required this.description,
    this.senderName,
    this.senderIban,
    this.referenceNo,
  });

  factory BankStatementParsedItem.fromJson(Map<String, dynamic> json) {
    return BankStatementParsedItem(
      transactionId: json['transaction_id'] ?? '',
      date: DateTime.tryParse(json['date'] ?? '') ?? DateTime.now(),
      amount: readDecimal(json, 'amount'),
      currency: json['currency'] ?? 'TRY',
      description: json['description'] ?? '',
      senderName: json['sender_name'],
      senderIban: json['sender_iban'],
      referenceNo: json['reference_no'],
    );
  }

  Map<String, dynamic> toJson() => {
    'transaction_id': transactionId,
    'date': date.toIso8601String().split('T').first,
    'amount': amount.toString(),
    'currency': currency,
    'description': description,
    'sender_name': senderName,
    'sender_iban': senderIban,
    'reference_no': referenceNo,
  };

  BankStatementParsedItem copyWith({
    String? transactionId,
    DateTime? date,
    Decimal? amount,
    String? currency,
    String? description,
    String? senderName,
    String? senderIban,
    String? referenceNo,
  }) {
    return BankStatementParsedItem(
      transactionId: transactionId ?? this.transactionId,
      date: date ?? this.date,
      amount: amount ?? this.amount,
      currency: currency ?? this.currency,
      description: description ?? this.description,
      senderName: senderName ?? this.senderName,
      senderIban: senderIban ?? this.senderIban,
      referenceNo: referenceNo ?? this.referenceNo,
    );
  }
}

/// What one debtor of a unit owes on the bank value date of a statement line.
class UnitDebtQuote {
  final String unitId;
  final String debtorType;
  final Decimal principal;
  final Decimal delayFee;
  final Decimal total;

  const UnitDebtQuote({
    required this.unitId,
    required this.debtorType,
    required this.principal,
    required this.delayFee,
    required this.total,
  });

  factory UnitDebtQuote.fromJson(Map<String, dynamic> json) => UnitDebtQuote(
    unitId: json['unit_id']?.toString() ?? '',
    debtorType: json['debtor_type']?.toString() ?? '',
    principal: readDecimal(json, 'principal'),
    delayFee: readDecimal(json, 'delay_fee'),
    total: readDecimal(json, 'total'),
  );
}

/// The role and payable-debt status resolved for a statement sender.
class ReconciliationPayer {
  final String role;
  final bool hasPayableDebt;
  final Decimal? payableDebt;
  final Map<String, Decimal>? assignmentDebts;

  /// Remaining debtors for the line's unit after earlier selected lines in the
  /// batch are simulated at their value dates; `null` when not simulated.
  final List<UnitDebtQuote>? debtors;

  const ReconciliationPayer(
    this.role, {
    this.hasPayableDebt = true,
    this.payableDebt,
    this.assignmentDebts,
    this.debtors,
  });
}

/// Open debt, late fee included, as a transfer with that value date finds it.
class ReconciliationDebtQuote {
  final List<UnitDebtQuote> items;

  const ReconciliationDebtQuote({required this.items});

  List<UnitDebtQuote> forUnit(String unitId) =>
      items.where((item) => item.unitId == unitId).toList(growable: false);

  factory ReconciliationDebtQuote.fromJson(Map<String, dynamic> json) =>
      ReconciliationDebtQuote(
        items: [
          for (final item in (json['items'] as List? ?? const []))
            UnitDebtQuote.fromJson(item as Map<String, dynamic>),
        ],
      );
}

class ReconciliationQueueItem {
  final String matchId;
  final BankStatementParsedItem transaction;
  final String? matchedUnitId;
  final String? matchedBlock;
  final int? matchedUnitNumber;
  final String? matchedResidentName;
  final int confidenceScore;

  /// The flat a manager chose by hand; null for an automatic match.
  final String? assignedUnitId;
  final String? matchedDueId;
  final Decimal? outstandingBalance;
  final bool amountMatchesBalance;
  final String status; // "ONAY_BEKLIYOR", "ONAYLANDI", "ESLESTIRILEMEDI"
  final String? notes;

  const ReconciliationQueueItem({
    required this.matchId,
    required this.transaction,
    this.matchedUnitId,
    this.matchedBlock,
    this.matchedUnitNumber,
    this.matchedResidentName,
    required this.confidenceScore,
    this.assignedUnitId,
    this.matchedDueId,
    this.outstandingBalance,
    required this.amountMatchesBalance,
    required this.status,
    this.notes,
  });

  String get matchedUnitDesc {
    if (matchedBlock != null && matchedUnitNumber != null) {
      final clean = matchedBlock!
          .replaceAll(RegExp(r'\s*blok\b', caseSensitive: false), '')
          .trim();
      return unitLabel(clean, matchedUnitNumber!);
    }
    return 'Belirlenemedi';
  }

  ReconciliationStatus get reconciliationStatus =>
      ReconciliationStatus.fromCode(status);

  bool get isApproved => reconciliationStatus == ReconciliationStatus.approved;
  bool get isPendingApproval =>
      reconciliationStatus == ReconciliationStatus.pending;

  /// Whether this row names a unit that confirmation can settle.
  bool get hasUnit =>
      (assignedUnitId != null && assignedUnitId!.trim().isNotEmpty) ||
      (matchedUnitId != null && matchedUnitId!.trim().isNotEmpty);

  /// Whether this row awaits approval with a valid unit assignment.
  bool get isApprovable => isPendingApproval && hasUnit;

  /// Whether this row must be treated as unmatched (explicitly unmatched or a
  /// pending row lacking any unit assignment).
  bool get isUnmatched =>
      status == 'ESLESTIRILEMEDI' || (isPendingApproval && !hasUnit);
  bool get isAlreadyUploaded =>
      reconciliationStatus == ReconciliationStatus.alreadyUploaded;
  bool get isRejected => reconciliationStatus == ReconciliationStatus.rejected;

  factory ReconciliationQueueItem.fromJson(Map<String, dynamic> json) {
    return ReconciliationQueueItem(
      matchId: json['match_id'] ?? '',
      transaction: BankStatementParsedItem.fromJson(
        Map<String, dynamic>.from(json['transaction'] ?? {}),
      ),
      matchedUnitId: json['matched_unit_id'],
      matchedBlock: json['matched_block'],
      matchedUnitNumber: json['matched_unit_number'],
      matchedResidentName: json['matched_resident_name'],
      confidenceScore: json['confidence_score'] ?? 0,
      assignedUnitId: json['assigned_unit_id']?.toString(),
      matchedDueId: json['matched_due_id'],
      outstandingBalance: readDecimalOrNull(json, 'outstanding_balance'),
      amountMatchesBalance: json['amount_matches_balance'] ?? false,
      status: json['status_code'] ?? json['status'] ?? 'ONAY_BEKLIYOR',
      notes: json['notes'],
    );
  }

  Map<String, dynamic> toJson(String siteId) {
    final (apiStatus, statusCode) = switch (status) {
      'ESLESTIRILEMEDI' || 'UNMATCHED' => ('UNMATCHED', 'ESLESTIRILEMEDI'),
      'ONAYLANDI' || 'APPROVED' => ('APPROVED', 'ONAYLANDI'),
      'MUKERRER_ISLEM' ||
      'ALREADY_PROCESSED' => ('ALREADY_PROCESSED', 'MUKERRER_ISLEM'),
      'REDDEDILDI' || 'REJECTED' => ('REJECTED', 'REDDEDILDI'),
      _ => ('PENDING_APPROVAL', 'ONAY_BEKLIYOR'),
    };
    return {
      'match_id': matchId,
      'site_id': siteId,
      'transaction': transaction.toJson(),
      'matched_unit_id': matchedUnitId,
      'assigned_unit_id': assignedUnitId,
      'matched_block': matchedBlock,
      'matched_unit_number': matchedUnitNumber,
      'matched_resident_name': matchedResidentName,
      'confidence_score': confidenceScore,
      'matched_due_id': matchedDueId,
      'outstanding_balance': outstandingBalance?.toString(),
      'amount_matches_balance': amountMatchesBalance,
      'status': apiStatus,
      'status_code': statusCode,
      'notes': notes,
    };
  }

  ReconciliationQueueItem copyWith({
    String? matchedUnitId,
    String? matchedBlock,
    int? matchedUnitNumber,
    String? matchedResidentName,
    int? confidenceScore,
    String? assignedUnitId,
    String? matchedDueId,
    Decimal? outstandingBalance,
    bool? amountMatchesBalance,
    String? status,
    String? notes,
  }) {
    return ReconciliationQueueItem(
      matchId: matchId,
      transaction: transaction,
      matchedUnitId: matchedUnitId ?? this.matchedUnitId,
      matchedBlock: matchedBlock ?? this.matchedBlock,
      matchedUnitNumber: matchedUnitNumber ?? this.matchedUnitNumber,
      matchedResidentName: matchedResidentName ?? this.matchedResidentName,
      confidenceScore: confidenceScore ?? this.confidenceScore,
      assignedUnitId: assignedUnitId ?? this.assignedUnitId,
      matchedDueId: matchedDueId ?? this.matchedDueId,
      outstandingBalance: outstandingBalance ?? this.outstandingBalance,
      amountMatchesBalance: amountMatchesBalance ?? this.amountMatchesBalance,
      status: status ?? this.status,
      notes: notes ?? this.notes,
    );
  }
}
