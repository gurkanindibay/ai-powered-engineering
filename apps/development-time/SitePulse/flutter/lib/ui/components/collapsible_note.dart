import 'package:flutter/material.dart';

/// A short note with its long legal or permission detail behind a toggle (UX11-5).
class CollapsibleNote extends StatefulWidget {
  const CollapsibleNote({
    super.key,
    required this.summary,
    required this.details,
    required this.expandLabel,
    this.expandedLabel = 'Kapat',
  });

  final String summary;
  final String details;
  final String expandLabel;
  final String expandedLabel;

  @override
  State<CollapsibleNote> createState() => _CollapsibleNoteState();
}

class _CollapsibleNoteState extends State<CollapsibleNote> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.summary, style: theme.textTheme.bodyMedium),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(widget.details, style: theme.textTheme.bodySmall),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() => _expanded = !_expanded),
            child: Text(_expanded ? widget.expandedLabel : widget.expandLabel),
          ),
        ),
      ],
    );
  }
}
