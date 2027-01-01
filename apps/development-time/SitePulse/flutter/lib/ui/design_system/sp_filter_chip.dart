import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../testing/test_id.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';

/// Themed Material [FilterChip] used by directory filters.
///
/// The chip applies a selection directly; use a button that opens
/// `showSpSelection` when the choice needs its own page. Filter state stays
/// with the caller.
class SpFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onSelected;
  final SpTone tone;

  /// Optional automation id (also used as the widget key).
  final String? id;

  /// Announces the chip as a tab of a section strip instead of a checkbox.
  /// The parent must carry [SemanticsRole.tabBar].
  final bool tab;

  const SpFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.tone = SpTone.info,
    this.id,
    this.tab = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = tone.accent(context);
    final chip = FilterChip(
      key: id == null ? null : Key(id!),
      label: Text(label),
      selected: selected,
      onSelected: onSelected == null ? null : (_) => onSelected!(),
      selectedColor: accent.withValues(alpha: 0.2),
      checkmarkColor: accent,
      labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: selected ? tone.foreground(context) : AppColors.textSecondary(context),
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          ),
    );
    final chipId = id;
    if (tab) {
      return Semantics(
        container: true,
        role: SemanticsRole.tab,
        identifier: kE2E ? chipId : null,
        label: label,
        selected: selected,
        enabled: onSelected != null,
        onTap: onSelected,
        excludeSemantics: true,
        child: chip,
      );
    }
    return chipId == null ? chip : testId(chipId, chip, label: label);
  }
}
