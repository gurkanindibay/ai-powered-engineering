import 'package:flutter/material.dart';

import '../../testing/test_id.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'sp_tone.dart';

/// Tonal outlined action button backed by [SpTone] colours.
///
/// Uses an [OutlinedButton] so focus, hover, ripple, disabled styling and the
/// minimum 48dp touch target come from Material rather than a hand-built
/// container. Pass [id] to attach both a widget [Key] and an automation
/// `testId`.
class SpTonalButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final SpTone tone;

  /// Optional automation id (also used as the widget key).
  final String? id;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final double iconSize;
  final double iconSpacing;
  final Color? iconColor;
  final Color? foregroundColor;

  const SpTonalButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.tone = SpTone.info,
    this.id,
    this.borderRadius = AppRadius.control,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    this.iconSize = 16,
    this.iconSpacing = AppSpacing.sm,
    this.iconColor,
    this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final fg = foregroundColor ?? tone.foreground(context);
    final button = OutlinedButton(
      key: id == null ? null : Key(id!),
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: tone.tint(context),
        side: BorderSide(color: tone.accent(context).withValues(alpha: 0.35)),
        padding: padding,
        minimumSize: const Size(0, kMinTouchTarget),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ExcludeSemantics(
            child: Icon(icon, size: iconSize, color: iconColor ?? fg),
          ),
          SizedBox(width: iconSpacing),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: fg,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
    final buttonId = id;
    return buttonId == null ? button : testId(buttonId, button, label: label);
  }
}
