/// Another active site manager or auditor eligible to approve a payment plan
/// (four-eyes).
class PaymentPlanApprover {
  final String id;
  final String fullName;
  final String role;

  const PaymentPlanApprover({
    required this.id,
    required this.fullName,
    required this.role,
  });

  factory PaymentPlanApprover.fromJson(Map<String, dynamic> j) =>
      PaymentPlanApprover(
        id: (j['id'] ?? '').toString(),
        fullName: (j['full_name'] ?? '').toString(),
        role: (j['role'] ?? '').toString(),
      );

  String get roleLabel => switch (role) {
    'SITE_MANAGER' => 'Site Yöneticisi',
    'AUDITOR' => 'Denetçi',
    _ => role,
  };

  String get displayLabel => '$fullName ($roleLabel)';
}
