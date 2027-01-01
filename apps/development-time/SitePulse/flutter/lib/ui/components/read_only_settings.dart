import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';

/// Marks a screen or section that only shows stored settings (UX12-3).
class ReadOnlyBadge extends StatelessWidget {
  const ReadOnlyBadge({super.key});

  @override
  Widget build(BuildContext context) => const Align(
    alignment: Alignment.centerLeft,
    child: SpStatusBadge(label: 'Salt okunur', tone: SpTone.neutral),
  );
}

/// A labelled read-only figure with its value aligned on the right.
class ReadOnlyFigureRow extends StatelessWidget {
  const ReadOnlyFigureRow({
    super.key,
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    trailing: Text(
      value,
      style: const TextStyle(
        fontWeight: FontWeight.w600,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
  );
}

/// A compact column of labelled read-only figures.
class ReadOnlyFigureList extends StatelessWidget {
  const ReadOnlyFigureList({super.key, required this.rows});

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (label, value) in rows)
        ReadOnlyFigureRow(label: label, value: value),
    ],
  );
}
