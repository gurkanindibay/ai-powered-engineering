import 'package:flutter/material.dart';
import 'package:sitepulse/ui/design_system/sp_clipboard.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';

import '../../testing/test_id.dart';
import 'audit_outcome_style.dart';
import 'audit_labels.dart';
import 'sp_dialog_pages.dart';

/// Opens the full detail of one audit event as a design-system sheet page.
Future<void> showAuditEventDetail(
  BuildContext context,
  AuditEvent event, {
  DateTime? now,
}) => showSpSheetPage<void>(
  context: context,
  title: auditDetailTitle,
  builder: (_) => AuditEventDetailSheet(event: event, now: now),
);

const double _labelWidth = 96;

class AuditEventDetailSheet extends StatelessWidget {
  final AuditEvent event;
  final DateTime? now;
  const AuditEventDetailSheet({super.key, required this.event, this.now});

  @override
  Widget build(BuildContext context) {
    final (tone, icon) = auditOutcomeStyle(event.outcome);
    final changes = auditFieldChanges(event.changes)
        .where((change) => auditFieldVisible(change.field))
        .toList();
    final requestId = event.requestId;
    final role = event.role;
    return testId(
      'audit_detail_sheet',
      ListView(
        key: const Key('audit_detail_sheet'),
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Text(
            auditEventActionLabel(event),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (event.supportGrantId != null) ...[
            const SizedBox(height: AppSpacing.sm),
            testId(
              'audit_detail_support_grant',
              const Align(
                key: Key('audit_detail_support_grant'),
                alignment: Alignment.centerLeft,
                child: SpStatusBadge(
                  label: auditSupportGrantBadge,
                  tone: SpTone.accent,
                  icon: Icons.support_agent,
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          _row(
            context,
            auditDetailTimeLabel,
            auditTimestampLabel(event.occurredAt, now: now),
          ),
          _row(context, auditDetailActorLabel, auditActorLabel(event)),
          if (role != null)
            _row(context, auditDetailRoleLabel, auditEnumLabel(role)),
          if (auditResourceLabel(event) case final resource?)
            _row(context, auditDetailResourceLabel, resource),
          if (auditSiteLabel(event) case final site?)
            _row(context, auditDetailSiteLabel, site),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Row(
              children: [
                SizedBox(
                  width: _labelWidth,
                  child: Text(
                    auditDetailOutcomeLabel,
                    style: _labelStyle(context),
                  ),
                ),
                SpStatusBadge(
                  label: auditOutcomeLabel(event),
                  tone: tone,
                  icon: icon,
                ),
              ],
            ),
          ),
          if (event.supportGrantId != null)
            _row(context, auditDetailSupportGrantLabel, event.supportGrantId!),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Row(
              children: [
                SizedBox(
                  width: _labelWidth,
                  child: Text(
                    auditDetailRequestIdLabel,
                    style: _labelStyle(context),
                  ),
                ),
                Expanded(
                  child: testId(
                    'audit_detail_request_id',
                    SelectableText(
                      requestId ?? auditDetailRequestIdNone,
                      key: const Key('audit_detail_request_id'),
                    ),
                  ),
                ),
                if (requestId != null)
                  testId(
                    'audit_detail_copy_request_id',
                    IconButton(
                      key: const Key('audit_detail_copy_request_id'),
                      icon: const Icon(Icons.copy_outlined),
                      tooltip: auditDetailCopyRequestId,
                      onPressed: () => spCopyToClipboard(
                        context,
                        requestId,
                        successMessage: auditDetailRequestIdCopied,
                        failureMessage: auditDetailCopyFailed,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            auditDetailChangesHeading,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AppSpacing.xs),
          if (changes.isEmpty)
            testId(
              'audit_detail_no_changes',
              const Text(
                auditDetailNoChanges,
                key: Key('audit_detail_no_changes'),
              ),
            )
          else
            for (var i = 0; i < changes.length; i++)
              _changeRow(context, changes[i], i),
        ],
      ),
    );
  }

  TextStyle? _labelStyle(BuildContext context) =>
      Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: AppColors.textSecondary(context));

  Widget _row(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: _labelWidth,
          child: Text(label, style: _labelStyle(context)),
        ),
        // Plain text: a selectable field is announced as a text box (#1740).
        Expanded(child: Text(value)),
      ],
    ),
  );

  Widget _changeRow(BuildContext context, AuditFieldChange c, int index) {
    final id = 'audit_detail_change_$index';
    final after = auditValueText(c.after, field: c.field);
    final before = auditValueText(c.before, field: c.field);
    final summary = c.hasBefore
        ? '${auditFieldLabel(c.field)}: $auditDetailBefore $before, $auditDetailAfter $after'
        : '${auditFieldLabel(c.field)}: $after';
    return testId(
      id,
      Semantics(
        container: true,
        label: summary,
        excludeSemantics: true,
        child: Padding(
          key: Key(id),
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                auditFieldLabel(c.field),
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              if (c.hasBefore)
                Text(
                  '$auditDetailBefore: $before',
                  style: TextStyle(color: AppColors.textSecondary(context)),
                ),
              Text(c.hasBefore ? '$auditDetailAfter: $after' : after),
            ],
          ),
        ),
      ),
    );
  }
}
