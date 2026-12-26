part of 'payments_phase3_models.dart';

/// A four-eyes request that the seller pays the installments accruing after the sale.
class SellerPaysOverrideItem {
  final int id;
  final String unitId;
  final String reason;
  final String requestedBy;
  final String status;
  final DateTime? transferDate;
  final String unitLabel;
  final String sellerName;
  final String buyerName;

  /// Installments an approval would bill to the seller.
  final List<SellerPaysInstallmentItem> installments;
  final Decimal? installmentsTotal;
  final String? decidedBy;
  final DateTime? decidedAt;
  final String? decisionNote;

  /// False on the caller's own request: another manager has to decide it.
  final bool callerCanApprove;

  const SellerPaysOverrideItem({
    required this.id,
    required this.unitId,
    required this.reason,
    required this.requestedBy,
    required this.status,
    this.transferDate,
    this.unitLabel = '',
    this.sellerName = '',
    this.buyerName = '',
    this.installments = const [],
    this.installmentsTotal,
    this.decidedBy,
    this.decidedAt,
    this.decisionNote,
    this.callerCanApprove = true,
  });

  factory SellerPaysOverrideItem.fromJson(Map<String, dynamic> j) => SellerPaysOverrideItem(
        id: _i(j, 'id'),
        unitId: _s(j, 'unit_id'),
        reason: _s(j, 'reason'),
        requestedBy: _s(j, 'requested_by'),
        status: _s(j, 'status'),
        transferDate: _d(j, 'transfer_date'),
        unitLabel: _s(j, 'unit_label'),
        sellerName: _s(j, 'seller_name'),
        buyerName: _s(j, 'buyer_name'),
        installments: _list(j['installments']).map(SellerPaysInstallmentItem.fromJson).toList(),
        installmentsTotal: readDecimalOrNull(j, 'installments_total'),
        decidedBy: j['decided_by']?.toString(),
        decidedAt: _d(j, 'decided_at'),
        decisionNote: j['decision_note']?.toString(),
        callerCanApprove: j['caller_can_approve'] != false,
      );
}

class SellerPaysInstallmentItem {
  final String projectTitle;
  final int installmentNumber;
  final DateTime? dueDate;
  final Decimal amount;

  const SellerPaysInstallmentItem({
    required this.projectTitle,
    required this.installmentNumber,
    this.dueDate,
    required this.amount,
  });

  factory SellerPaysInstallmentItem.fromJson(Map<String, dynamic> j) => SellerPaysInstallmentItem(
        projectTitle: _s(j, 'project_title'),
        installmentNumber: _i(j, 'installment_number'),
        dueDate: _d(j, 'due_date'),
        amount: readDecimal(j, 'amount'),
      );
}
