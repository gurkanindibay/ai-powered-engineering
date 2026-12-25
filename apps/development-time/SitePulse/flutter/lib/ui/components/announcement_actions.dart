import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../testing/test_id.dart';

/// The cockpit's announcement buttons: publish one, or manage the published.
class AnnouncementActions extends StatelessWidget {
  const AnnouncementActions({super.key, this.onPublish, this.onManage});

  final VoidCallback? onPublish;
  final VoidCallback? onManage;

  Widget _label(BuildContext context, String text) => Text(
    text,
    style: TextStyle(
      color: AppColors.primaryText(context),
      fontSize: 12,
      fontWeight: FontWeight.bold,
    ),
  );

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      if (onPublish != null)
        testId(
          'btn_create_announcement',
          OutlinedButton.icon(
            key: const Key('btn_create_announcement'),
            onPressed: onPublish,
            icon: const Icon(
              Icons.campaign_outlined,
              size: 16,
              color: AppColors.accentCyan,
            ),
            label: _label(context, 'Duyuru Yayınla'),
          ),
        ),
      if (onManage != null)
        testId(
          'btn_manage_announcements',
          TextButton.icon(
            key: const Key('btn_manage_announcements'),
            onPressed: onManage,
            icon: const Icon(
              Icons.history_outlined,
              size: 16,
              color: AppColors.accentCyan,
            ),
            label: _label(context, 'Yayınlanan Duyurular'),
          ),
        ),
    ],
  );
}
