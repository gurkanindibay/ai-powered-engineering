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
