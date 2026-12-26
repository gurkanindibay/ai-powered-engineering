import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

import '../../l10n/app_strings.dart';
import '../components/audit_labels.dart';
import 'finance/dispute_cards.dart';
import 'widgets/finance_hub_widgets.dart';

/// The resident's own disputes with management's answer (#1862).
class ResidentDisputeList extends StatefulWidget {
  const ResidentDisputeList({super.key, required this.load});

  final Future<List<DisputeItem>> Function() load;

  @override
  State<ResidentDisputeList> createState() => _ResidentDisputeListState();
}

class _ResidentDisputeListState extends State<ResidentDisputeList> {
  late final Future<List<DisputeItem>> _future = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<List<DisputeItem>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Text(AppStrings.userErrorMessage(snapshot.error));
      }
      final disputes = snapshot.data ?? const <DisputeItem>[];
      if (disputes.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: AppSpacing.md),
          Text('İtirazlarım', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppSpacing.sm),
          for (final d in disputes)
            FinanceHubRow(
              id: 'resident_dispute_${d.id}',
              title: disputeLiability(d),
              subtitle: [
                'Gerekçeniz: ${d.reason}',
                if (d.resolutionNote != null)
                  'Yönetimin yanıtı: ${d.resolutionNote}',
              ].join('\n'),
              amount: d.openAmount,
              badge: SpStatusBadge(
                label: recordStatusLabel(d.status),
                tone: disputeTone(d.status),
              ),
            ),
        ],
      );
    },
  );
}
