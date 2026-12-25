import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../payments/widgets/finance_hub_widgets.dart';
import 'issue_report_status_page.dart';

/// Filed fault reports, newest first: one flat's ([unitId]) or the whole site's.
/// The site list (no [unitId]) is the manager's, who can change each status.
class IssueReportList extends StatefulWidget {
  const IssueReportList({super.key, this.unitId});

  final String? unitId;

  @override
  State<IssueReportList> createState() => _IssueReportListState();
}

class _IssueReportListState extends State<IssueReportList> {
  late Future<List<FinanceRecord>> _reports = _load();

  Future<List<FinanceRecord>> _load() async => RepositoryRegistry
      .financeOperations()
      .issueReports(unitId: widget.unitId);

  Widget _note(BuildContext context, String text) => Text(
    text,
    style: TextStyle(
      color: AppColors.textSecondary(context),
      fontSize: SpFontSize.body,
    ),
  );

  Future<void> _respond(FinanceRecord r) async {
    final saved = await IssueReportStatusPage.open(context, r);
    if (saved && mounted) {
      setState(() {
        _reports = _load();
      });
    }
  }

  Widget _row(FinanceRecord r) {
    final unit = r['unit_label']?.toString() ?? '';
    final category = r['category']?.toString() ?? '';
    final created = DateTime.tryParse(r['created_at']?.toString() ?? '');
    final status = r['status']?.toString() ?? '';
    final note = r['status_note']?.toString() ?? '';
    return FinanceHubRow(
      id: 'issue_report_${r['id']}',
      title: unit.isEmpty ? category : '$unit · $category',
      subtitle: [
        r['description']?.toString() ?? '',
        'TLP-${r['id']}',
        if (created != null)
          DateFormat('dd.MM.yyyy HH:mm').format(created.toLocal()),
        if (note.isNotEmpty) 'Yönetim notu: $note',
      ].join(' · '),
      badge: SpStatusBadge(
        label: issueReportStatusLabels[status] ?? 'Bilinmiyor',
        tone: issueReportStatusTone(status),
      ),
      actions: [
        if (widget.unitId == null)
          FinanceHubAction(
            'issue_report_respond_${r['id']}',
            'Durumu güncelle',
            () => _respond(r),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<FinanceRecord>>(
    future: _reports,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      final reports = snap.data;
      if (reports == null) return _note(context, 'Talepler alınamadı.');
      if (reports.isEmpty) return _note(context, 'Talep bildirimi yok.');
      return Column(children: [for (final r in reports) _row(r)]);
    },
  );
}
