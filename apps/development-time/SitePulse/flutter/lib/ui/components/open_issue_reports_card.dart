import 'package:flutter/material.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';

import '../../testing/test_id.dart';
import '../payments/finance_hub_page.dart';
import 'app_fullscreen_page.dart';

/// Tells the manager on the home screen that residents' fault reports are
/// waiting (#1875). Renders nothing when there is none.
class OpenIssueReportsCard extends StatefulWidget {
  const OpenIssueReportsCard({
    super.key,
    required this.siteName,
    this.repository,
  });

  final String siteName;
  final FinanceOperationsRepository? repository;

  @override
  State<OpenIssueReportsCard> createState() => _OpenIssueReportsCardState();
}

class _OpenIssueReportsCardState extends State<OpenIssueReportsCard> {
  int _open = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final repository =
          widget.repository ?? RepositoryRegistry.financeOperations();
      final reports = await repository.issueReports();
      final open = reports.where((r) => r['status'] == 'OPEN').length;
      if (mounted) setState(() => _open = open);
    } catch (error, stackTrace) {
      // The reports stay reachable through the finance desk.
      AppLogger.warn(
        'Open issue reports request failed',
        tag: 'IssueReports',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _openReports() async {
    await AppFullscreenPage.push<Object?>(
      context: context,
      builder: (_) => FinanceHubPage(
        siteName: widget.siteName,
        initialSection: FinanceSection.requests,
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_open == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: testId(
        'cockpit_issue_reports',
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            key: const Key('cockpit_issue_reports'),
            leading: const Icon(Icons.build_outlined),
            title: Text(
              '$_open açık talep / arıza bildirimi',
              style: const TextStyle(
                fontSize: SpFontSize.body,
                fontWeight: FontWeight.bold,
              ),
            ),
            subtitle: const Text('Durumunu güncellemek için açın.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openReports,
          ),
        ),
      ),
    );
  }
}
