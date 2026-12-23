import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';

import '../app_fullscreen_page.dart';

/// Collects and confirms a finding comment; pops with the comment.
class AuditorFindingPage extends StatefulWidget {
  const AuditorFindingPage({super.key, required this.periodName});

  final String periodName;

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
    final confirmed = await AppFullscreenPage.pushConfirmation(
      context: context,
      title: AppStrings.auditorFindingConfirmTitle,
      message: AppStrings.auditorFindingConfirmMessage(
        widget.periodName,
        comment,
      ),
      confirmLabel: AppStrings.auditorFindingConfirmAction,
    );
    if (confirmed == true && mounted) Navigator.pop(context, comment);
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: AppStrings.auditorReviewRaiseFinding,
    subtitle: widget.periodName,
    bottomBar: AppFullscreenPage.buildBottomBar(
      context: context,
      children: [
        FilledButton(
          onPressed: _comment.text.trim().isEmpty
              ? null
              : _confirm,
          child: const Text(AppStrings.auditorReviewSubmitFinding),
        ),
      ],
    ),
    child: TextField(
      controller: _comment,
      maxLength: 500,
      maxLines: 5,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(
        labelText: AppStrings.auditorReviewFindingCommentLabel,
      ),
    ),
  );
}
