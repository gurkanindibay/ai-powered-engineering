import 'package:flutter/material.dart';

import '../../features/payments/widgets/collections_workspace_panel.dart';
import '../../payments/finance_hub_page.dart';
import '../app_fullscreen_page.dart';

/// The aging segment of dues management: debt by age, then the collections
/// workspace, which reloads when the aging list sends reminders.
class DuesAgingSection extends StatefulWidget {
  /// Builds the aging list; it calls the callback after sending reminders.
  final Widget Function(VoidCallback onRemindersSent) agingBuilder;
  final String siteName;

  /// Period the workspace is filtered by when opened from a period link.
  final String? workspacePeriod;

  const DuesAgingSection({
    super.key,
    required this.agingBuilder,
    required this.siteName,
    this.workspacePeriod,
  });

  @override
  State<DuesAgingSection> createState() => _DuesAgingSectionState();
}

class _DuesAgingSectionState extends State<DuesAgingSection> {
  int _reminderRevision = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        widget.agingBuilder(() => setState(() => _reminderRevision++)),
        const SizedBox(height: 16),
        CollectionsWorkspacePanel(
          // Rebuilds the panel when a period link changes its filter; not an automation target.
          // testid-lint: ignore
          key: ValueKey('collections_workspace_${widget.workspacePeriod}'),
          initialPeriod: widget.workspacePeriod,
          revision: _reminderRevision,
          onLegalCaseSelected: () => AppFullscreenPage.push<Object?>(
            context: context,
            builder: (ctx) => FinanceHubPage(
              siteName: widget.siteName,
              initialSection: FinanceSection.collections,
            ),
          ),
        ),
      ],
    );
  }
}
