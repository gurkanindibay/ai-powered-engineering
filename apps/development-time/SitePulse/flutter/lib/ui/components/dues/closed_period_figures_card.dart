import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

/// A labelled closing-period figure block with right-aligned amounts (UX12-3).
class ClosedPeriodFiguresCard extends StatelessWidget {
  const ClosedPeriodFiguresCard({
    super.key,
    required this.heading,
    required this.rows,
  });

  final String heading;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 360),
    child: SizedBox(
      width: double.infinity,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(heading, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              for (final (label, amount) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(child: Text(label)),
                      const SizedBox(width: 12),
                      Text(
                        amount,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
