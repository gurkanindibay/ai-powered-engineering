import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';

import '../../testing/test_id.dart';
import 'audit_labels.dart';

/// Tone and icon for an outcome; the text label is always shown beside them.
(SpTone, IconData) auditOutcomeStyle(AuditOutcome outcome) => switch (outcome) {
  AuditOutcome.success => (SpTone.success, Icons.check_circle_outline),
  AuditOutcome.denied => (SpTone.warning, Icons.block),
  AuditOutcome.failure => (SpTone.danger, Icons.error_outline),
  AuditOutcome.unknown => (SpTone.neutral, Icons.help_outline),
};

/// One audit row: action, time, actor and resource as separate readable lines,
/// plus an outcome badge announced as one labelled value.
class AuditEventTile extends StatelessWidget {
  final AuditEvent event;
  final DateTime? now;
  const AuditEventTile({super.key, required this.event, this.now});

  @override
  Widget build(BuildContext context) {
    final outcome = auditOutcomeLabel(event);
    final (tone, icon) = auditOutcomeStyle(event.outcome);
    final id = 'audit_event_${event.eventId}';
    return testId(
      id,
      ListTile(
        key: Key(id),
        contentPadding: EdgeInsets.zero,
        title: Text(auditActionLabel(event.action)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(auditTimeLabel(event.occurredAt, now: now)),
            Text(auditActorLabel(event)),
            Text(auditResourceLabel(event)),
          ],
        ),
        trailing: Semantics(
          label: '$auditOutcomePrefix: $outcome',
          excludeSemantics: true,
          child: SpStatusBadge(label: outcome, tone: tone, icon: icon),
        ),
      ),
    );
  }
}
