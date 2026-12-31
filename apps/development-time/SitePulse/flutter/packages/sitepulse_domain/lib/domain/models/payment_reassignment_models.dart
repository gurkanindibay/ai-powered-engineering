import 'package:decimal/decimal.dart';

import '../formatting/json_decimal.dart';

/// A request to reverse a receipt and replace it on the selected unit.
class PaymentReassignment {
  final String id;
  final String siteId;
  final String originalReceiptNumber;
  final String originalUnitId;
  final String targetUnitId;
  final String targetPayerRole;
  final String? targetPayerName;
  final Decimal amount;
  final String reason;
  final String status;
  final String requestedBy;
  final String? decisionNote;
  final bool callerCanApprove;

  const PaymentReassignment({
    required this.id,
    required this.siteId,
    required this.originalReceiptNumber,
    required this.originalUnitId,
    required this.targetUnitId,
    required this.targetPayerRole,
    required this.amount,
    required this.reason,
    required this.status,
    required this.requestedBy,
    this.targetPayerName,
    this.decisionNote,
    this.callerCanApprove = true,
  });

  factory PaymentReassignment.fromJson(Map<String, dynamic> json) =>
      PaymentReassignment(
        id: json['id'].toString(),
        siteId: json['site_id'].toString(),
        originalReceiptNumber: json['original_receipt_number'].toString(),
        originalUnitId: json['original_unit_id'].toString(),
        targetUnitId: json['target_unit_id'].toString(),
        targetPayerRole: json['target_payer_role'].toString(),
        targetPayerName: json['target_payer_name']?.toString(),
        amount: readDecimal(json, 'amount'),
        reason: json['reason']?.toString() ?? '',
        status: json['status']?.toString() ?? '',
        requestedBy: json['requested_by']?.toString() ?? '',
        decisionNote: json['decision_note']?.toString(),
        callerCanApprove: json['caller_can_approve'] == true,
      );
}

/// One liability in the server's indicative reassignment allocation.
class PaymentReassignmentPreviewItem {
  final String dueId;
  final String period;
  final String expenseType;
  final String debtorType;
  final Decimal appliedPrincipal;
  final Decimal appliedPenalty;
  final Decimal remaining;

  const PaymentReassignmentPreviewItem({
    required this.dueId,
    required this.period,
    required this.expenseType,
    required this.debtorType,
    required this.appliedPrincipal,
    required this.appliedPenalty,
    required this.remaining,
  });

  Decimal get applied => appliedPrincipal + appliedPenalty;

  factory PaymentReassignmentPreviewItem.fromJson(Map<String, dynamic> json) =>
      PaymentReassignmentPreviewItem(
        dueId: json['due_id']?.toString() ?? '',
        period: json['period']?.toString() ?? '',
        expenseType: json['expense_type']?.toString() ?? '',
        debtorType: json['debtor_type']?.toString() ?? '',
        appliedPrincipal: _requiredAmount(json, 'applied_principal'),
        appliedPenalty: _requiredAmount(json, 'applied_penalty'),
        remaining: _requiredAmount(json, 'remaining'),
      );
}

/// A preview does not change the ledger and can change before approval.
class PaymentReassignmentPreview {
  final List<PaymentReassignmentPreviewItem> items;
  final Decimal advance;
  final Decimal excess;
  final bool mayChange;

  const PaymentReassignmentPreview({
    required this.items,
    required this.advance,
    required this.excess,
    required this.mayChange,
  });

  factory PaymentReassignmentPreview.fromJson(Map<String, dynamic> json) =>
      PaymentReassignmentPreview(
        items: [
          for (final item in json['items'] as List<dynamic>)
            PaymentReassignmentPreviewItem.fromJson(
              item as Map<String, dynamic>,
            ),
        ],
        advance: _requiredAmount(json, 'advance'),
        excess: _requiredAmount(json, 'excess'),
        mayChange: json['may_change'] == true,
      );
}

Decimal _requiredAmount(Map<String, dynamic> json, String key) =>
    readDecimalOrNull(json, key) ??
    (throw FormatException('Invalid reassignment preview amount', key));
