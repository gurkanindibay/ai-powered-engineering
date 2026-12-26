class ExpenseSignatureItem {
  final String name;
  final String role;
  final DateTime? signedAt;
  final bool selfApproved;
  const ExpenseSignatureItem({
    required this.name,
    required this.role,
    this.signedAt,
    this.selfApproved = false,
  });
  factory ExpenseSignatureItem.fromJson(Map<String, dynamic> j) =>
      ExpenseSignatureItem(
        name: j['name']?.toString() ?? '',
        role: j['role']?.toString() ?? '',
        signedAt: DateTime.tryParse(j['signed_at']?.toString() ?? ''),
        selfApproved: j['self_approved'] == true,
      );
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

class DecisionItem {
  final int number;
  final DateTime? decidedOn;
  final String title;
  final String outcome;
  final int yes;
  final int no;
  final String text;
  final String rule;
  final String? attachmentRef;
  final int? fiscalYear;
  final DecisionMeeting? meeting;
  const DecisionItem({required this.number, this.decidedOn, required this.title, required this.outcome, required this.yes, required this.no, this.text = '', this.rule = '', this.attachmentRef, this.fiscalYear, this.meeting});

  /// Recorded from the paper book: no vote was held in the app.
  bool get recordedWithoutVoting => rule == 'RECORDED';
  factory DecisionItem.fromJson(Map<String, dynamic> j) => DecisionItem(
        number: (j['decision_number'] as num?)?.toInt() ?? 0,
        decidedOn: DateTime.tryParse(j['decided_on']?.toString() ?? ''),
        title: j['title']?.toString() ?? '',
        outcome: j['outcome']?.toString() ?? '',
        yes: (j['yes_count'] as num?)?.toInt() ?? 0,
        no: (j['no_count'] as num?)?.toInt() ?? 0,
        text: j['text']?.toString() ?? '',
        rule: j['rule']?.toString() ?? '',
        attachmentRef: j['attachment_ref']?.toString(),
        fiscalYear: j['fiscal_year'] as int?,
        meeting: j['meeting'] == null
            ? null
            : DecisionMeeting.fromJson(j['meeting'] as Map<String, dynamic>),
      );
}
