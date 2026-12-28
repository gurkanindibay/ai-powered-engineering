import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';

import 'package:sitepulse/l10n/governance_strings.dart';

import '../components/audit_labels.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';

import 'widgets/finance_hub_widgets.dart';

/// The decision book list entry; tapping it opens the decision.
Widget decisionBookRow(BuildContext context, DecisionItem decision) =>
    FinanceHubRow(
      id: 'decision_${decision.number}',
      title: 'Karar ${decision.number}: ${decision.title}',
      subtitle: [
        if (decision.decidedOn case final on?)
          DateFormat('dd.MM.yyyy').format(on),
        if (decision.fiscalYear case final year?) '$year mali yılı onayı',
        if (!decision.recordedWithoutVoting)
          'kabul ${decision.yes} / ret ${decision.no}',
      ].join(' · '),
      badge: SpStatusBadge(
        label: recordStatusLabel(decision.outcome),
        tone: decision.outcome == 'ACCEPTED' ? SpTone.success : SpTone.danger,
      ),
      onTap: () => AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => DecisionDetailPage(decision: decision),
      ),
    );

/// One entry of the decision book, read only.
class DecisionDetailPage extends StatelessWidget {
  const DecisionDetailPage({super.key, required this.decision});

  final DecisionItem decision;

  @override
  Widget build(BuildContext context) {
    final meeting = decision.meeting;
    final at = meeting?.scheduledAt?.toLocal();
    return AppFullscreenPage(
      title: 'Karar ${decision.number}',
      subtitle: decision.title,
      child: testId(
        'decision_detail',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(decision.text),
            const SizedBox(height: AppSpacing.lg),
            Text(
              decision.outcome == 'ACCEPTED'
                  ? GovernanceStrings.decisionAccepted
                  : GovernanceStrings.decisionRejected,
            ),
            if (decision.decidedOn case final decidedOn?)
              Text(
                GovernanceStrings.decisionDecidedOn(
                  DateFormat('dd.MM.yyyy').format(decidedOn),
                ),
              ),
            Text(switch (decision.fiscalYear) {
              final year? => GovernanceStrings.decisionFiscalYear(year),
              null => GovernanceStrings.decisionNoFiscalYear,
            }),
            Text(GovernanceStrings.decisionRule(_rule(decision.rule))),
            if (!decision.recordedWithoutVoting)
              Text(GovernanceStrings.decisionVotes(decision.yes, decision.no)),
            if (meeting != null) ...[
              Text(
                GovernanceStrings.decisionMeeting(
                  '${meeting.location}${at == null ? '' : ' · ${DateFormat('dd.MM.yyyy HH:mm').format(at)}'}',
                ),
              ),
              Text(
                GovernanceStrings.decisionQuorum(
                  meeting.unitsPresent,
                  meeting.unitsTotal,
                  meeting.landSharePresent,
                  meeting.landShareTotal,
                ),
              ),
            ],
            if (decision.attachmentRef case final reference?)
              Text(GovernanceStrings.decisionAttachment(reference)),
          ],
        ),
      ),
    );
  }

  String _rule(String code) => switch (code) {
    'SIMPLE' => GovernanceStrings.decisionRuleSimple,
    'TWO_THIRDS' => GovernanceStrings.decisionRuleTwoThirds,
    'FOUR_FIFTHS' => GovernanceStrings.decisionRuleFourFifths,
    'UNANIMOUS' => GovernanceStrings.decisionRuleUnanimous,
    'RECORDED' => GovernanceStrings.decisionRuleRecorded,
    _ => code,
  };
}
