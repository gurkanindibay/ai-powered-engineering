import 'package:flutter/material.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

import '../../components/audit_labels.dart';
import '../widgets/finance_hub_widgets.dart';

/// The management's virman requests. A rejection asks for the reason the
/// resident will read.
class VirmanRequestRows extends StatelessWidget {
  const VirmanRequestRows({
    super.key,
    required this.requests,
    required this.toneOf,
    required this.onDecide,
  });

  final List<VirmanRequestItem> requests;
  final SpTone Function(String status) toneOf;
  final void Function(int id, bool approve, String? reason) onDecide;

  Future<void> _reject(BuildContext context, int id) async {
    final reason = await showSpTextPrompt(
      context: context,
      title: 'Virman talebini reddet',
      label: 'Ret gerekçesi',
      message: 'Gerekçe sakine gösterilir.',
      minLength: 3,
    );
    if (reason != null) onDecide(id, false, reason);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final v in requests)
        FinanceHubRow(
          id: 'virman_request_${v.id}',
          title:
              '${v.unitLabel}: ${debtorLabel(v.sourceDebtor)} → ${debtorLabel(v.targetDebtor)}',
          subtitle: [
            if (v.requesterName != null) v.requesterName!,
            if (v.note != null) v.note!,
            if (v.status == 'REJECTED' && v.decisionNote != null)
              'Ret gerekçesi: ${v.decisionNote}',
          ].join(' · '),
          amount: v.amount,
          badge: SpStatusBadge(
            label: recordStatusLabel(v.status),
            tone: toneOf(v.status),
          ),
          actions: [
            if (v.status == 'PENDING') ...[
              FinanceHubAction(
                'virman_approve_${v.id}',
                'Onayla',
                () => onDecide(v.id, true, null),
              ),
              FinanceHubAction(
                'virman_reject_${v.id}',
                'Reddet',
                () => _reject(context, v.id),
              ),
            ],
          ],
        ),
    ],
  );
}
