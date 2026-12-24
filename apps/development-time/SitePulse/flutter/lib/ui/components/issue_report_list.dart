import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/community_api.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../payments/widgets/finance_hub_widgets.dart';

/// Filed fault reports, newest first: one flat's ([unitId]) or the whole site's.
class IssueReportList extends StatefulWidget {
  const IssueReportList({super.key, this.unitId});

  final String? unitId;

  @override
  State<IssueReportList> createState() => _IssueReportListState();
}

class _IssueReportListState extends State<IssueReportList> {
  late final Future<List<IssueReportItem>?> _reports =
      CommunityApi.fetchIssueReports(unitId: widget.unitId);

  Widget _note(BuildContext context, String text) => Text(
    text,
    style: TextStyle(
      color: AppColors.textSecondary(context),
      fontSize: SpFontSize.body,
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<List<IssueReportItem>?>(
    future: _reports,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      final reports = snap.data;
      if (reports == null) return _note(context, 'Talepler alınamadı.');
      if (reports.isEmpty) return _note(context, 'Talep bildirimi yok.');
      return Column(
        children: [
          for (final r in reports)
            FinanceHubRow(
              id: 'issue_report_${r.id}',
              title: r.unitLabel.isEmpty
                  ? r.category
                  : '${r.unitLabel} · ${r.category}',
              subtitle: [
                r.description,
                'TLP-${r.id}',
                if (r.createdAt != null)
                  DateFormat('dd.MM.yyyy HH:mm').format(r.createdAt!.toLocal()),
              ].join(' · '),
            ),
        ],
      );
    },
  );
}
