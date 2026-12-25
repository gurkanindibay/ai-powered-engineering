import 'package:flutter/material.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';

import '../../l10n/app_strings.dart';
import '../../testing/test_id.dart';
import '../design_system/sp_feedback.dart';
import 'app_fullscreen_page.dart';

/// Server codes of a fault report's status, in the order a report moves.
const Map<String, String> issueReportStatusLabels = {
  'OPEN': 'Açık',
  'IN_PROGRESS': 'İşlemde',
  'RESOLVED': 'Çözüldü',
};

SpTone issueReportStatusTone(String status) => switch (status) {
  'RESOLVED' => SpTone.success,
  'IN_PROGRESS' => SpTone.info,
  _ => SpTone.warning,
};

/// The manager's answer to one report: a status and an optional note the
/// resident reads.
class IssueReportStatusPage extends StatefulWidget {
  const IssueReportStatusPage({super.key, required this.report});

  final FinanceRecord report;

  /// Returns true when the answer was saved.
  static Future<bool> open(BuildContext context, FinanceRecord report) async =>
      await Navigator.push<bool>(
        context,
        MaterialPageRoute<bool>(
          builder: (_) => IssueReportStatusPage(report: report),
        ),
      ) ??
      false;

  @override
  State<IssueReportStatusPage> createState() => _IssueReportStatusPageState();
}

class _IssueReportStatusPageState extends State<IssueReportStatusPage> {
  late String _status = widget.report['status']?.toString() ?? 'OPEN';
  late final _note = TextEditingController(
    text: widget.report['status_note']?.toString() ?? '',
  );
  bool _saving = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await RepositoryRegistry.financeOperations().updateIssueReport(
        widget.report['id'] as int,
        {
          'site_id': widget.report['site_id']?.toString(),
          'status': _status,
          'note': _note.text,
        },
      );
      if (!mounted) return;
      SpToast.success(context, 'Talep güncellendi.');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      SpToast.error(context, AppStrings.userErrorMessage(e));
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Talep TLP-${widget.report['id']}',
    icon: const Icon(Icons.build_outlined),
    bottomBar: AppFullscreenPage.buildBottomBar(
      context: context,
      children: [
        SizedBox(
          width: double.infinity,
          child: testId(
            'issue_report_status_save',
            ElevatedButton(
              key: const Key('issue_report_status_save'),
              onPressed: _saving ? null : _save,
              child: const Text('Kaydet'),
            ),
          ),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // In the body so a long description is never cut (#1875).
        testId(
          'issue_report_description',
          Text(
            widget.report['description']?.toString() ?? '',
            key: const Key('issue_report_description'),
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            for (final entry in issueReportStatusLabels.entries)
              testId(
                'issue_report_status_${entry.key}',
                ChoiceChip(
                  key: Key('issue_report_status_${entry.key}'),
                  label: Text(entry.value),
                  selected: _status == entry.key,
                  onSelected: (_) => setState(() => _status = entry.key),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        testId(
          'issue_report_status_note',
          TextFormField(
            key: const Key('issue_report_status_note'),
            textInputAction: TextInputAction.newline,
            controller: _note,
            minLines: 3,
            maxLines: 6,
            maxLength: 2000,
            decoration: const InputDecoration(
              labelText: 'Sakine not (isteğe bağlı)',
              alignLabelWithHint: true,
            ),
          ),
        ),
      ],
    ),
  );
}
