import '../../../../testing/test_id.dart';

import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';

class ResidentActionsRow extends StatelessWidget {
  final bool isOwner;
  final bool canInvite;
  final VoidCallback onReceiptsTap;
  final VoidCallback onInviteTap;
  final VoidCallback onRequestsTap;
  final VoidCallback onAnnouncementsTap;

  /// Real number of site announcements; the badge is hidden when zero.
  final int announcementCount;

  /// True when viewing a past unit after moving out (#2173).
  final bool isHistoricalUnit;

  const ResidentActionsRow({
    super.key,
    required this.isOwner,
    this.canInvite = false,
    required this.onReceiptsTap,
    required this.onInviteTap,
    required this.onRequestsTap,
    required this.onAnnouncementsTap,
    this.announcementCount = 0,
    this.isHistoricalUnit = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // 1. Receipts & Past Statements
        _buildActionButton(
          context,
          icon: Icons.receipt_long_outlined,
          label: 'Makbuzlar',
          actionId: 'receipts',
          color: AppColors.primary,
          onTap: onReceiptsTap,
        ),
        // 2. Invite Resident / Family: only the owner may invite (STORY-04-07, UNIT_INVITE_CO_RESIDENT).
        if (isOwner && canInvite && !isHistoricalUnit)
          _buildActionButton(
            context,
            icon: SpIcons.personAdd,
            label: 'Sakin Davet',
            actionId: 'invite',
            color: AppColors.accentOrange,
            badgeText: 'Malik',
            badgeColor: AppColors.accentOrange,
            onTap: onInviteTap,
          ),
        // 3. Maintenance Request / Issue Reporting
        if (!isHistoricalUnit)
          _buildActionButton(
            context,
            icon: Icons.build_circle_outlined,
            label: 'Talep / Arıza',
            actionId: 'requests',
            color: AppColors.accentCyan,
            onTap: onRequestsTap,
          ),
        // 4. Site Announcements
        _buildActionButton(
          context,
          icon: Icons.campaign_outlined,
          label: 'Duyurular',
          actionId: 'announcements',
          color: AppColors.accentGreen,
          badgeText: announcementCount > 0 ? '$announcementCount' : null,
          badgeColor: AppColors.accentGreen,
          onTap: onAnnouncementsTap,
        ),
      ],
    );
  }

  Widget _buildActionButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
    required String actionId,
    String? badgeText,
    Color? badgeColor,
  }) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: testId(
          'resident_action_$actionId',
          MergeSemantics(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.surface(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icon, color: color, size: 20),
                      ),
                      if (badgeText != null) ...[
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color:
                                badgeColor ??
                                (isOwner
                                    ? AppColors.accentOrange
                                    : AppColors.border(context)),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badgeText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        label,
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
