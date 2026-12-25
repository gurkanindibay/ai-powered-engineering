import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import '../dashboard/dashboard_controller.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

/// Developer shortcut for the home owner account created in this session.
class DevProvisionedHomeOwnerCard extends StatelessWidget {
  final DashboardController controller;
  final ProvisionedHomeOwnerCredentials account;
  final void Function(String email, String? password) onPrefill;

  const DevProvisionedHomeOwnerCard({
    super.key,
    required this.controller,
    required this.account,
    required this.onPrefill,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.accentGreen.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.accentGreen, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: [
                    const Icon(
                      Icons.star,
                      color: AppColors.accentGreen,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Yeni Eklenen Kat Maliki',
                      style: TextStyle(
                        color: AppColors.successText(context),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accentGreen.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    unitLabel(account.block, account.unitNo),
                    style: TextStyle(
                      color: AppColors.successText(context),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            account.ownerName,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            'E-posta: ${account.email} | Hesap, kişiye gönderilen etkinleştirme bağlantısıyla açılır.',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                onPrefill(account.email, null);
                controller.loginAsProvisionedHomeOwner();
              },
              icon: const Icon(Icons.check_circle_outline, size: 18),
              label: Text(
                '${account.ownerName} Olarak Hemen Gir',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.successFill,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Developer shortcut for the site manager account created in this session.
class DevProvisionedSiteCard extends StatelessWidget {
  final DashboardController controller;
  final ProvisionedSiteCredentials account;
  final SiteAdminActivePath adminPath;
  final void Function(String email, String? password) onPrefill;

  const DevProvisionedSiteCard({
    super.key,
    required this.controller,
    required this.account,
    required this.adminPath,
    required this.onPrefill,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.accentCyan.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.accentCyan, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: [
                    const Icon(
                      Icons.apartment,
                      color: AppColors.accentCyan,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Yeni Oluşturulan Site Yöneticisi',
                      style: TextStyle(
                        color: AppColors.primaryText(context),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accentCyan.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    account.siteName,
                    style: TextStyle(
                      color: AppColors.primaryText(context),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            account.adminName,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            'E-posta: ${account.adminEmail} | Şifre: ${account.temporaryPassword}',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                onPrefill(account.adminEmail, account.temporaryPassword);
                controller.loginAsProvisionedSiteManager(adminPath: adminPath);
              },
              icon: const Icon(Icons.check_circle_outline, size: 18),
              label: Text(
                '${account.siteName} Yöneticisi Olarak Gir',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryFill,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
