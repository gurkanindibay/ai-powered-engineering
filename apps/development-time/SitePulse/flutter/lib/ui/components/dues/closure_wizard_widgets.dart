import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

/// Bordered summary/confirmation card shared by month and year close wizards.
class ClosureSummaryCard extends StatelessWidget {
  const ClosureSummaryCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: child,
    );
  }
}

/// Tinted outcome banner shared by month and year close wizards.
class ClosureOutcomeBanner extends StatelessWidget {
  const ClosureOutcomeBanner({
    super.key,
    required this.tone,
    required this.icon,
    required this.child,
  });

  final SpTone tone;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tone.tint(context),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: tone.accent(context).withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: tone.foreground(context)),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: child),
        ],
      ),
    );
  }
}
