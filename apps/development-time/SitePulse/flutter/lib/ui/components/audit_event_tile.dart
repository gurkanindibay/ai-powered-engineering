import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';

import '../../testing/test_id.dart';
import 'audit_event_detail_sheet.dart';
import 'audit_labels.dart';
import 'audit_outcome_style.dart';

export 'audit_outcome_style.dart';

/// One audit row: action, time, actor and resource as separate readable lines,
/// plus an outcome badge announced as one labelled value.
class AuditEventTile extends StatelessWidget {
  final AuditEvent event;
  final DateTime? now;

  /// Overrides the default tap action (opening the detail sheet).
  final VoidCallback? onTap;
  const AuditEventTile({super.key, required this.event, this.now, this.onTap});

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
        onTap: onTap ?? () => showAuditEventDetail(context, event, now: now),
        title: Wrap(
          spacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(auditEventActionLabel(event)),
            if (event.supportGrantId != null)
              testId(
                '${id}_support_grant',
                const SpStatusBadge(
                  label: auditSupportGrantBadge,
                  tone: SpTone.accent,
                  icon: Icons.support_agent,
                ),
              ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(auditTimestampLabel(event.occurredAt, now: now)),
            Text(auditActorLabel(event)),
            if (auditResourceLabel(event) case final resource?) Text(resource),
            if (auditSiteLabel(event) case final site?) Text(site),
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
