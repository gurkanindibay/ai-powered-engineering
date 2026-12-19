import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';

/// Tone and icon for an outcome; the text label is always shown beside them.
(SpTone, IconData) auditOutcomeStyle(AuditOutcome outcome) => switch (outcome) {
  AuditOutcome.success => (SpTone.success, Icons.check_circle_outline),
  AuditOutcome.denied => (SpTone.warning, Icons.block),
  AuditOutcome.failure => (SpTone.danger, Icons.error_outline),
  AuditOutcome.unknown => (SpTone.neutral, Icons.help_outline),
};
