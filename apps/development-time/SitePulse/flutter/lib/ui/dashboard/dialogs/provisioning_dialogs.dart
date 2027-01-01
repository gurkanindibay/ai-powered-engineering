import 'package:sitepulse/l10n/handoff_strings.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tonal_button.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import '../../components/sp_dialog_pages.dart';
import '../../design_system/sp_clipboard.dart';
import '../../residents/activation_status.dart';
import '../dashboard_controller.dart';

void showApprovalSuccessDialog(BuildContext context, ApprovalSuccessInfo info) {
  showSpSheetPage<void>(
    context: context,
    title: 'Başvuru Onaylandı!',
    builder: (ctx) => Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Başvuru Onaylandı!',
              style: TextStyle(
                color: AppColors.textPrimary(ctx),
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${info.fullName} (${info.flatDesc})',
              style: TextStyle(color: AppColors.textSecondary(ctx)),
            ),
            const SizedBox(height: 12),
            Text(
              'Kullanıcının başvurusu onaylandı ve sisteme dahil edildi.',
              style: TextStyle(color: AppColors.textPrimary(ctx), fontSize: 14),
            ),
            const SizedBox(height: 16),
            Text(
              'Üretilen Geçici Sakin Şifresi:',
              style: TextStyle(
                color: AppColors.textSecondary(ctx),
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.card(ctx),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.accentGreen),
              ),
              child: testId(
                'approval_credentials_password',
                SelectableText(
                  info.temporaryPassword,
                  style: TextStyle(
                    color: AppColors.successText(ctx),
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
                label: info.temporaryPassword,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              AppStrings.registrationPasswordSharingNotice,
              style: TextStyle(
                color: AppColors.textSecondary(ctx),
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            SpTonalButton(
              id: 'btn_copy_approval_password',
              label: AppStrings.registrationCopyPassword,
              icon: Icons.copy,
              onPressed: () async {
                await spCopyToClipboard(
                  ctx,
                  info.temporaryPassword,
                  successMessage: AppStrings.registrationPasswordCopied,
                );
              },
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: testId(
                'btn_close_approval_dialog',
                ElevatedButton(
                  key: const Key('btn_close_approval_dialog'),
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.successFill,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    AppStrings.ok,
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void showSiteProvisionedDialog(
  BuildContext context,
  DashboardController controller,
  ProvisionedSiteCredentials creds,
) {
  final title = creds.isRenewal
      ? 'Geçici Yönetim Şifresi Yenilendi!'
      : 'Yeni Site & Yönetici Hazır!';
  final subtitle = creds.isRenewal
      ? '${creds.siteName} yöneticisi için yeni bir geçici şifre üretildi. Yönetici ilk girişte şifresini değiştirmek zorundadır.'
      : '${creds.siteName} başarıyla platforma kaydedildi.';
  final icon = creds.isRenewal ? SpIcons.accessKey : Icons.apartment;

  var masked = false;

  AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => AppFullscreenPage(
      title: title,
      icon: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.accentCyan.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: AppColors.accentCyan, size: 20),
      ),
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: ctx,
        children: [
          testId(
            'btn_close_site_credentials',
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                controller.fetchSaasSites();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryFill,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                AppStrings.ok,
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // In the body, not the app bar, so it wraps in full at 375px.
          Text(subtitle),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Yönetici: ${creds.adminName} (${creds.adminEmail})',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Geçici Yönetim Şifresi:',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.accentCyan),
            ),
            child: StatefulBuilder(
              builder: (_, setState) {
                final shown = masked ? '••••••••••••' : creds.temporaryPassword;
                return Row(
                  children: [
                    Expanded(
                      child: testId(
                        'site_credentials_password',
                        SelectableText(
                          shown,
                          style: TextStyle(
                            color: AppColors.primaryText(context),
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                          ),
                        ),
                        label: shown,
                      ),
                    ),
                    testId(
                      'btn_toggle_site_password',
                      IconButton(
                        key: const Key('btn_toggle_site_password'),
                        tooltip: masked ? 'Şifreyi göster' : 'Şifreyi gizle',
                        icon: Icon(
                          masked ? Icons.visibility : Icons.visibility_off,
                        ),
                        onPressed: () => setState(() => masked = !masked),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (creds.temporaryPasswordExpiresAt case final expiresAt?) ...[
            const SizedBox(height: AppSpacing.sm),
            testId(
              'site_credentials_expiry',
              Text(
                HandoffStrings.temporaryPasswordValidUntil(expiresAt),
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 13,
                ),
              ),
              label: HandoffStrings.temporaryPasswordValidUntil(expiresAt),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          SpTonalButton(
            id: 'btn_copy_site_password',
            label: AppStrings.registrationCopyPassword,
            icon: Icons.copy,
            onPressed: () async {
              await spCopyToClipboard(
                ctx,
                creds.temporaryPassword,
                successMessage: AppStrings.registrationPasswordCopied,
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),
          const SpGuidanceCard(
            icon: SpIcons.info,
            title: 'Bu şifre yalnızca bir kez gösterilir',
            message:
                'Ekranı kapatmadan şifreyi kopyalayıp yöneticiye güvenli bir kanaldan iletin. '
                'Yönetici e-posta adresi ve bu şifreyle giriş yapar, ilk girişte yeni şifre belirler.',
            tone: SpTone.warning,
          ),
        ],
      ),
    ),
  );
}

void showHomeOwnerProvisionedDialog(
  BuildContext context,
  ProvisionedHomeOwnerCredentials creds,
) {
  AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => AppFullscreenPage(
      title: 'Sakin Kaydedildi!',
      subtitle:
          '${creds.ownerName} (${unitLabel(creds.block, creds.unitNo)}) başarıyla eklendi.',
      icon: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.accentGreen.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(
          SpIcons.personAdd,
          color: AppColors.accentGreen,
          size: 20,
        ),
      ),
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: ctx,
        children: [
          testId(
            'btn_close_resident_provisioned',
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.successFill,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                AppStrings.ok,
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          testId(
            'resident_activation_status',
            SpGuidanceCard(
              icon: creds.activationStatus == 'SENT'
                  ? Icons.mark_email_read_outlined
                  : Icons.report_gmailerrorred_outlined,
              title: creds.activationStatus == 'SENT'
                  ? 'Etkinleştirme bağlantısı gönderildi'
                  : 'Etkinleştirme bekliyor',
              message: activationStatusMessage(
                creds.activationStatus,
                creds.email,
              ),
              tone: creds.activationStatus == 'SENT'
                  ? SpTone.success
                  : SpTone.warning,
              tonedBorder: true,
            ),
            label: activationStatusMessage(creds.activationStatus, creds.email),
          ),
          for (final warning in creds.warnings) ...[
            const SizedBox(height: AppSpacing.md),
            testId(
              'resident_warning_${warning.toLowerCase()}',
              SpGuidanceCard(
                icon: SpIcons.info,
                title: 'Kontrol edin',
                message: registrationWarningMessage(warning),
                tone: SpTone.warning,
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
