import 'package:flutter/material.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'sp_tone.dart';

/// Shared module identity and wrapping actions, placed before section navigation.
class SpPageHeader extends StatelessWidget {
  const SpPageHeader({
    super.key,
    required this.title,
    required this.icon,
    this.subtitle,
    this.actions = const [],
    this.compactTrailing,
  });

  final String title;
  final IconData icon;
  final String? subtitle;
  final List<Widget> actions;

  /// Inline actions for space-constrained module headers. The compact layout
  /// omits [icon] to reserve room for these actions.
  final Widget? compactTrailing;

  @override
  Widget build(BuildContext context) => compactTrailing != null
      ? ListTile(
          contentPadding: EdgeInsets.zero,
          title: Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          subtitle: subtitle == null || subtitle!.isEmpty ? null : Text(subtitle!),
          trailing: compactTrailing,
        )
      : Container(
    width: double.infinity,
    padding: const EdgeInsets.all(AppSpacing.lg),
    decoration: BoxDecoration(
      color: AppColors.surface(context),
      borderRadius: BorderRadius.circular(AppRadius.card),
      border: Border.all(color: AppColors.border(context)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(icon, color: SpTone.info.accent(context)),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: actions,
          ),
        ],
      ],
    ),
  );
}
