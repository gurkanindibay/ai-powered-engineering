import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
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
              decision.outcome == 'ACCEPTED' ? 'Kabul edildi' : 'Reddedildi',
            ),
            if (decision.decidedOn case final decidedOn?)
              Text(
                'Karar tarihi: ${DateFormat('dd.MM.yyyy').format(decidedOn)}',
              ),
            if (decision.fiscalYear case final year?) Text('Mali yıl: $year'),
            Text('Karar kuralı: ${_rule(decision.rule)}'),
            if (!decision.recordedWithoutVoting)
              Text('Oylar: kabul ${decision.yes} / ret ${decision.no}'),
            if (meeting != null) ...[
              Text(
                'Toplantı: ${meeting.location}${at == null ? '' : ' · ${DateFormat('dd.MM.yyyy HH:mm').format(at)}'}',
              ),
              Text(
                'Yeter sayısı: bağımsız bölüm ${meeting.unitsPresent} / ${meeting.unitsTotal} · arsa payı ${meeting.landSharePresent} / ${meeting.landShareTotal}',
              ),
            ],
            if (decision.attachmentRef case final reference?)
              Text('Ek belge: $reference'),
          ],
        ),
      ),
    );
  }

  String _rule(String code) => switch (code) {
    'SIMPLE' => 'Basit çoğunluk',
    'TWO_THIRDS' => 'Üçte iki',
    'FOUR_FIFTHS' => 'Beşte dört',
    'UNANIMOUS' => 'Oy birliği',
    'RECORDED' => 'Karar defterinden kayıt (uygulamada oylanmadı)',
    _ => code,
  };
}
