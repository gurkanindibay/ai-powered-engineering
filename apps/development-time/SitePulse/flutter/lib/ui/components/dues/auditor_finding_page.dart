import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';

import '../app_fullscreen_page.dart';

/// Collects and confirms a finding comment, or with [resolving] the note that
/// closes it; pops with the text.
class AuditorFindingPage extends StatefulWidget {
  const AuditorFindingPage({
    super.key,
    required this.periodName,
    this.resolving = false,
    this.totals,
  });

  final String periodName;
  final bool resolving;

  /// Month totals on the confirmation so the auditor confirms against figures.
  final String? totals;

  @override
  State<AuditorFindingPage> createState() => _AuditorFindingPageState();
}

class _AuditorFindingPageState extends State<AuditorFindingPage> {
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final comment = _comment.text.trim();
    final base = widget.resolving
        ? AppStrings.auditorResolveConfirmMessage(widget.periodName, comment)
        : AppStrings.auditorFindingConfirmMessage(widget.periodName, comment);
    final totals = widget.totals;
    final message = totals == null || totals.isEmpty ? base : '$base\n$totals';
    final confirmed = await AppFullscreenPage.pushConfirmation(
      context: context,
      title: widget.resolving
          ? AppStrings.auditorResolveConfirmTitle
          : AppStrings.auditorFindingConfirmTitle,
      message: message,
      confirmLabel: widget.resolving
          ? AppStrings.auditorResolveConfirmAction
          : AppStrings.auditorFindingConfirmAction,
    );
    if (confirmed == true && mounted) Navigator.pop(context, comment);
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: widget.resolving
        ? AppStrings.auditorReviewResolveFinding
        : AppStrings.auditorReviewRaiseFinding,
    subtitle: widget.periodName,
    bottomBar: AppFullscreenPage.buildBottomBar(
      context: context,
      children: [
        FilledButton(
          onPressed: _comment.text.trim().isEmpty ? null : _confirm,
          child: Text(
            widget.resolving
                ? AppStrings.auditorResolveConfirmAction
                : AppStrings.auditorReviewSubmitFinding,
          ),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.totals case final totals?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(totals),
          ),
        TextField(
          controller: _comment,
          maxLength: 500,
          maxLines: 5,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: widget.resolving
                ? AppStrings.auditorResolveNoteLabel
                : AppStrings.auditorReviewFindingCommentLabel,
          ),
        ),
      ],
    ),
  );
}
