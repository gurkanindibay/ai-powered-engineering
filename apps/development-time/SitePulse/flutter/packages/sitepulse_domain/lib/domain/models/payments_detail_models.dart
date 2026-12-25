class ExpenseSignatureItem {
  final String name;
  final String role;
  final DateTime? signedAt;
  const ExpenseSignatureItem({required this.name, required this.role, this.signedAt});
  factory ExpenseSignatureItem.fromJson(Map<String, dynamic> j) =>
      ExpenseSignatureItem(name: j['name']?.toString() ?? '', role: j['role']?.toString() ?? '', signedAt: DateTime.tryParse(j['signed_at']?.toString() ?? ''));
}

/// The meeting a decision was voted in, with its quorum.
class DecisionMeeting {
  final DateTime? scheduledAt;
  final String location;
  final int unitsPresent;
  final int unitsTotal;
  final int landSharePresent;
  final int landShareTotal;
  const DecisionMeeting({this.scheduledAt, required this.location, required this.unitsPresent, required this.unitsTotal, required this.landSharePresent, required this.landShareTotal});
  factory DecisionMeeting.fromJson(Map<String, dynamic> j) {
    final quorum = j['quorum'] as Map<String, dynamic>? ?? const {};
    return DecisionMeeting(
      scheduledAt: DateTime.tryParse(j['scheduled_at']?.toString() ?? ''),
      location: j['location']?.toString() ?? '',
      unitsPresent: (quorum['units_present'] as num?)?.toInt() ?? 0,
      unitsTotal: (quorum['units_total'] as num?)?.toInt() ?? 0,
      landSharePresent: (quorum['land_share_present'] as num?)?.toInt() ?? 0,
      landShareTotal: (quorum['land_share_total'] as num?)?.toInt() ?? 0,
    );
  }
}
