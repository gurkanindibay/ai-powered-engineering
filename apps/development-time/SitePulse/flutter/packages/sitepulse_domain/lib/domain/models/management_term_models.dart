/// Elected manager and auditor terms (TM-1–TM-12).
library;

/// One person's term; [endsBefore] is the next election date.
class ManagementTerm {
  final String userId;
  final String fullName;
  final String role;
  final String startsOn;
  final String? endsBefore;
  final String decisionRef;

  const ManagementTerm({
    required this.userId,
    required this.fullName,
    required this.role,
    required this.startsOn,
    required this.decisionRef,
    this.endsBefore,
  });

  bool get isManager => role == 'SITE_MANAGER';
}

class ManagementOverview {
  /// 1, or 2 where the management plan says so.
  final int termYears;
  final List<ManagementTerm> terms;

  /// The management stays in office, but no assembly was held in time.
  final bool assemblyOverdue;
  final String? assemblyDeadline;
  final int? planMonth;
  final String? planArticle;

  /// Escalation codes for the assembly and provisional budget deadlines.
  final List<String> warnings;
  final String? provisionalBudgetDeadline;
  final String? siteToday;

  const ManagementOverview({
    required this.termYears,
    required this.terms,
    required this.assemblyOverdue,
    this.assemblyDeadline,
    this.planMonth,
    this.planArticle,
    this.warnings = const [],
    this.provisionalBudgetDeadline,
    this.siteToday,
  });

  factory ManagementOverview.fromJson(Map<String, dynamic> json) {
    final names = json['names'] as Map<String, dynamic>? ?? const {};
    return ManagementOverview(
      termYears: json['term_years'] as int,
      assemblyOverdue: json['assembly_overdue'] as bool,
      assemblyDeadline: json['assembly_deadline'] as String?,
      planMonth:
          (json['assembly_schedule'] as Map<String, dynamic>?)?['plan_month']
              as int?,
      planArticle:
          (json['assembly_schedule'] as Map<String, dynamic>?)?['plan_article']
              as String?,
      warnings: (json['warnings'] as List<dynamic>? ?? const [])
          .map((code) => code as String)
          .toList(),
      provisionalBudgetDeadline: json['provisional_budget_deadline'] as String?,
      siteToday: json['site_today'] as String?,
      terms: [
        for (final row in json['terms'] as List<dynamic>)
          ManagementTerm(
            userId: row['user_id'] as String,
            fullName: names[row['user_id']] as String? ?? '',
            role: row['role'] as String,
            startsOn: row['starts_on'] as String,
            endsBefore: row['ends_before'] as String?,
            decisionRef: row['decision_ref'] as String,
          ),
      ],
    );
  }
}

/// An accepted decisions-book entry an election can be recorded from.
class ElectionDecision {
  final int id;
  final int number;
  final String decidedOn;
  final String title;

  const ElectionDecision({
    required this.id,
    required this.number,
    required this.decidedOn,
    required this.title,
  });
}

class ElectionCandidate {
  final String userId;
  final String fullName;

  const ElectionCandidate({required this.userId, required this.fullName});
}

class ElectionOptions {
  final List<ElectionDecision> decisions;
  final List<ElectionCandidate> candidates;

  const ElectionOptions({required this.decisions, required this.candidates});

  factory ElectionOptions.fromJson(Map<String, dynamic> json) =>
      ElectionOptions(
        decisions: [
          for (final row in json['decisions'] as List<dynamic>)
            ElectionDecision(
              id: row['decision_id'] as int,
              number: row['decision_number'] as int,
              decidedOn: row['decided_on'] as String,
              title: row['title'] as String,
            ),
        ],
        candidates: [
          for (final row in json['candidates'] as List<dynamic>)
            ElectionCandidate(
              userId: row['user_id'] as String,
              fullName: row['full_name'] as String,
            ),
        ],
      );
}
