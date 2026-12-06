import 'package:flutter/material.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../testing/test_id.dart';

/// One selectable account in a developer quick-pick list.
class DevQuickPick {
  final String title;
  final String subtitle;
  final String actionLabel;
  final Color color;
  final VoidCallback onSelected;

  /// Optional automation id for the select button.
  final String? automationId;

  const DevQuickPick({
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.color,
    required this.onSelected,
    this.automationId,
  });
}

/// A titled list of developer quick-pick accounts.
class DevQuickPickList extends StatelessWidget {
  final String title;
  final List<DevQuickPick> items;

  const DevQuickPickList({super.key, required this.title, required this.items});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        for (final item in items) _buildTile(context, item),
      ],
    );
  }

  Widget _buildTile(BuildContext context, DevQuickPick item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border(context)),
      ),
      // A Wrap, not a Row: on narrow screens or large text the button moves to
      // its own line instead of overflowing.
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                Text(
                  item.subtitle,
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            _withId(
              item,
              ElevatedButton(
                onPressed: item.onSelected,
                style: ElevatedButton.styleFrom(
                  backgroundColor: item.color.withValues(alpha: 0.15),
                  foregroundColor: AppColors.accentText(context, item.color),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  item.actionLabel,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _withId(DevQuickPick item, Widget child) =>
      item.automationId == null ? child : testId(item.automationId!, child);
}
