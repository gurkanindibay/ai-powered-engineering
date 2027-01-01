import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';

import '../../../domain/logging/app_logger.dart';
import '../../../testing/test_id.dart';
import '../app_fullscreen_page.dart';
import '../read_only_settings.dart';
import 'permission_catalog.dart';

/// "Yetkilerim": what the signed-in user may do, grouped by task.
class PermissionsPage extends StatefulWidget {
  final UserSession session;

  const PermissionsPage({super.key, required this.session});

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> {
  /// Up to this many permissions fit on one screen, so every group starts open.
  static const _maxExpanded = 8;

  static const _iconSize = AppSpacing.xl;

  @override
  void initState() {
    super.initState();
    final unknown = [
      for (final p in widget.session.permissions)
        if (p.isGranted && !permissionCatalog.containsKey(p.code)) p.code,
    ];
    if (unknown.isNotEmpty) {
      AppLogger.warn(
        'Permission codes without a label',
        context: {'codes': unknown},
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final groups = groupPermissions(session.permissions);
    final total = groups.values.fold<int>(
      0,
      (sum, items) => sum + items.length,
    );
    final limit = permissionLimitFor(session.role);
    final text = Theme.of(context).textTheme;
    final secondary = AppColors.textSecondary(context);

    return AppFullscreenPage(
      title: 'Yetkilerim',
      subtitle: session.role.displayName,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ReadOnlyBadge(),
          const SizedBox(height: 8),
          Text(
            'Geçerli olduğu yer: ${permissionAreaFor(session)}',
            style: text.bodyMedium?.copyWith(
              color: AppColors.textPrimary(context),
            ),
          ),
          if (limit != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(limit, style: text.bodyMedium?.copyWith(color: secondary)),
          ],
          const SizedBox(height: AppSpacing.md),
          if (groups.isEmpty)
            Text(
              'Hesabınıza tanımlı yetki bulunmuyor.',
              style: text.bodyMedium?.copyWith(color: secondary),
            ),
          for (final MapEntry(key: group, value: items) in groups.entries)
            testId(
              'permission_group_${group.name}',
              ExpansionTile(
                key: Key('permission_group_${group.name}'),
                initiallyExpanded: total <= _maxExpanded,
                tilePadding: EdgeInsets.zero,
                // Lines the rows up with the group title, past its icon.
                childrenPadding: const EdgeInsets.only(
                  left: _iconSize + AppSpacing.lg,
                  bottom: AppSpacing.sm,
                ),
                leading: Icon(group.icon, size: _iconSize, color: secondary),
                title: Text(
                  '${group.label} (${items.length})',
                  style: text.titleSmall?.copyWith(
                    color: AppColors.textPrimary(context),
                  ),
                ),
                children: [for (final item in items) _PermissionRow(item)],
              ),
            ),
        ],
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  final PermissionInfo info;

  const _PermissionRow(this.info);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
    child: SizedBox(
      width: double.infinity,
      // Wraps the badge under the label on narrow screens and large text.
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            info.label,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.textPrimary(context)),
          ),
          if (info.needsStepUp)
            const SpStatusBadge(
              label: 'Ek doğrulama',
              icon: Icons.lock_outline,
              tone: SpTone.neutral,
            ),
        ],
      ),
    ),
  );
}
