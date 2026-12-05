import 'package:decimal/decimal.dart';

/// A scheduled installment to include when creating a capital project.
class CapitalProjectInstallmentDraft {
  final int number;
  final int total;
  final DateTime dueDate;
  final Decimal budget;
  final Decimal percentage;

  const CapitalProjectInstallmentDraft({
    required this.number,
    required this.total,
    required this.dueDate,
    required this.budget,
    required this.percentage,
  });

  Map<String, Object> toJson() => {
    'installment_number': number,
    'total_installments': total,
    'due_date': _date(dueDate),
    'installment_budget': budget.toString(),
    'percentage': percentage.toString(),
  };
}

/// Input required to create a capital project.
class CapitalProjectDraft {
  final String siteId;
  final String title;
  final String category;
  final String? description;
  final Decimal totalBudget;
  final String allocationBasis;
  final DateTime targetStartDate;
  final DateTime? targetCompletionDate;
  final String? contractorName;
  final String? contractorTaxNo;
  final String? contractorIban;
  final Decimal? contractAmount;
  final List<CapitalProjectInstallmentDraft> installments;

  const CapitalProjectDraft({
    required this.siteId,
    required this.title,
    required this.category,
    this.description,
    required this.totalBudget,
    required this.allocationBasis,
    required this.targetStartDate,
    this.targetCompletionDate,
    this.contractorName,
    this.contractorTaxNo,
    this.contractorIban,
    this.contractAmount,
    this.installments = const [],
  });

  Map<String, Object?> toJson() => {
    'site_id': siteId,
    'title': title,
    'category': category,
    'description': description,
    'total_budget': totalBudget.toString(),
    'allocation_basis': allocationBasis,
    'target_start_date': _date(targetStartDate),
    if (targetCompletionDate != null)
      'target_completion_date': _date(targetCompletionDate!),
    'contractor_name': contractorName,
    'contractor_tax_no': contractorTaxNo,
    'contractor_iban': contractorIban,
    if (contractAmount != null) 'contract_amount': contractAmount.toString(),
    if (installments.isNotEmpty)
      'installments': installments.map((item) => item.toJson()).toList(),
  };
}

/// Input required to record a contractor disbursement.
class CapitalDisbursementDraft {
  final String milestoneName;
  final String? invoiceNumber;
  final Decimal amount;
  final DateTime disbursementDate;
  final String recipientName;
  final String recipientIban;
  final String? paymentReference;
  final String disbursementMethod;
  final String? notes;

  const CapitalDisbursementDraft({
    required this.milestoneName,
    this.invoiceNumber,
    required this.amount,
    required this.disbursementDate,
    required this.recipientName,
    required this.recipientIban,
    this.paymentReference,
    required this.disbursementMethod,
    this.notes,
  });

  Map<String, Object?> toJson() => {
    'milestone_name': milestoneName,
    'invoice_number': invoiceNumber,
    'amount': amount.toString(),
    'disbursement_date': _date(disbursementDate),
    'recipient_name': recipientName,
    'recipient_iban': recipientIban,
    'payment_reference': paymentReference,
    'disbursement_method': disbursementMethod,
    'notes': notes,
  };
}

String _date(DateTime value) => value.toIso8601String().substring(0, 10);
