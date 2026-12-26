import 'package:sitepulse/l10n/handoff_strings.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';
import '../dashboard_controller.dart';

Future<void> showAddSiteDialog(BuildContext context, DashboardController controller) {
  final nameCtrl = TextEditingController();
  final cityCtrl = TextEditingController();
  final addressCtrl = TextEditingController();
  final adminNameCtrl = TextEditingController();
  final adminEmailCtrl = TextEditingController();
  final adminPhoneCtrl = TextEditingController();
  final blocksCtrl = TextEditingController();
  final formKey = GlobalKey<FormState>();
  bool isSaving = false;
  String? localError;
  final emailFieldKey = GlobalKey<FormFieldState<String>>();
  // The address the server refused as already registered.
  String? takenEmail;

  // The login used when the e-mail field stays blank; announced on the form.
  String generatedLogin(String siteName) {
    if (controller.isTestMode) return 'yonetici@sitepulse.internal';
    final tag = foldTurkish(siteName.trim()).replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    return 'yonetici.${tag.isNotEmpty ? tag : "site"}@sitepulse.internal';
  }

  Future<void> submitNewSite(
    BuildContext ctx,
    StateSetter setDialogState,
  ) async {
    // Enter reaches this even while the button is disabled.
    if (isSaving) return;
    final siteName = nameCtrl.text.trim();
    final adminName = adminNameCtrl.text.trim();
    final adminEmail = adminEmailCtrl.text.trim();

    // Validates every field at once; each shows its own message.
    if (!(formKey.currentState?.validate() ?? false)) return;

    final effectiveAdminEmail = adminEmail.isNotEmpty
        ? adminEmail
        : generatedLogin(siteName);

    final nameKey = foldTurkish(siteName);
    if (controller.saasSites.any((s) => foldTurkish(s.name.trim()) == nameKey)) {
      final confirmed = await AppFullscreenPage.pushConfirmation(
        context: ctx,
        title: 'Aynı adda site var',
        message: '"$siteName" adında bir site zaten kayıtlı. Yine de yeni bir site oluşturulsun mu?',
        confirmLabel: 'Yine de oluştur',
        cancelLabel: AppStrings.cancel,
        confirmId: 'duplicate_site_confirm_btn',
        cancelId: 'duplicate_site_cancel_btn',
      );
      if (confirmed != true || !ctx.mounted) return;
    }

    setDialogState(() {
      isSaving = true;
      localError = null;
      takenEmail = null;
    });

    final blocks = blocksCtrl.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    bool isClosed = false;
    try {
      final success = await controller.registerNewSite(
        name: siteName,
        city: cityCtrl.text.trim(),
        address: addressCtrl.text.trim(),
        adminName: adminName,
        adminEmail: effectiveAdminEmail,
        adminPhone: adminPhoneCtrl.text.trim(),
        blocks: blocks,
      );

      if (success) {
        if (ctx.mounted) {
          isClosed = true;
          Navigator.pop(ctx);
        }
        controller.fetchSaasSites();
      } else {
        final refusal = controller.lastSiteRegistrationError;
        // Any code here means the address is taken.
        final emailTaken = controller.authSessionStore.lastSiteRegistrationErrorCode != null;
        setDialogState(() {
          isSaving = false;
          if (emailTaken) {
            takenEmail = effectiveAdminEmail;
          } else {
            localError =
                refusal ?? 'Site kaydedilemedi. Lütfen bilgileri kontrol ediniz.';
          }
        });
        if (emailTaken) formKey.currentState?.validate();
      }
    } catch (e) {
      setDialogState(() {
        isSaving = false;
        localError = AppStrings.userErrorMessage(e);
      });
    } finally {
      if (!isClosed && ctx.mounted) {
        setDialogState(() {
          isSaving = false;
        });
      }
    }
  }

  return AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AppFullscreenPage(
        title: 'Yeni Site / Kompleks Kaydet',
        subtitle: 'Yeni Site Kurulumu ve Yönetici Atama',
        icon: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.accentCyan.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.apartment,
            color: AppColors.accentCyan,
            size: 20,
          ),
        ),
        bottomBar: AppFullscreenPage.buildBottomBar(
          context: ctx,
          // The save label is long; give it the wider share on a phone.
          flexes: const [1, 2],
          children: [
            OutlinedButton(
              onPressed: isSaving ? null : () => Navigator.pop(ctx),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                side: BorderSide(color: AppColors.border(context)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                AppStrings.cancel,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            testId(
              'btn_save_new_site',
              ElevatedButton(
                key: const Key('btn_save_new_site'),
                onPressed: isSaving
                    ? null
                    : () => submitNewSite(ctx, setDialogState),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: isSaving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Siteyi Kaydet & Yetkilendir',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
              ),
            ),
          ],
        ),
        child: Form(
          key: formKey,
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (localError != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.accentRed),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: AppColors.accentRed,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        localError!,
                        style: TextStyle(
                          color: AppColors.dangerText(context),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            testId(
              'add_site_name_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                controller: nameCtrl,
                // The e-mail helper below names the login made from this.
                onChanged: (_) {
                  setDialogState(() {});
                  // A blank e-mail takes its login from the name, so a
                  // taken-address error must be checked again here.
                  if (takenEmail != null) emailFieldKey.currentState?.validate();
                },
                validator: (v) => (v ?? '').trim().isEmpty ? 'Site adı zorunludur.' : null,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Site / Proje Adı *',
                  labelStyle: TextStyle(
                    color: AppColors.textSecondary(context),
                  ),
                  filled: true,
                  fillColor: AppColors.card(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'add_site_city_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                controller: cityCtrl,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Şehir',
                  hintText: 'İstanbul',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  labelStyle: TextStyle(
                    color: AppColors.textSecondary(context),
                  ),
                  filled: true,
                  fillColor: AppColors.card(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'add_site_address_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                controller: addressCtrl,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Adres',
                  labelStyle: TextStyle(
                    color: AppColors.textSecondary(context),
                  ),
                  filled: true,
                  fillColor: AppColors.card(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'add_site_blocks_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                key: const Key('add_site_blocks_field'),
                controller: blocksCtrl,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Bloklar (virgülle ayırın)',
                  hintText: 'A Blok, B Blok',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  helperText: 'Sakin eklerken bu bloklar seçilir. Boş bırakılırsa blok oluşturulmaz.',
                  helperMaxLines: 3,
                  helperStyle: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                  labelStyle: TextStyle(
                    color: AppColors.textSecondary(context),
                  ),
                  filled: true,
                  fillColor: AppColors.card(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  prefixIcon: const Icon(
                    Icons.domain,
                    size: 20,
                    color: AppColors.accentCyan,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'add_site_admin_name_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                controller: adminNameCtrl,
                validator: (v) => (v ?? '').trim().isEmpty ? 'Yönetici ad soyad zorunludur.' : null,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Yönetici Ad Soyad *',
                  labelStyle: TextStyle(
                    color: AppColors.textSecondary(context),
                  ),
                  filled: true,
                  fillColor: AppColors.card(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'add_site_admin_email_field',
              TextFormField(
                key: emailFieldKey,
                textInputAction: TextInputAction.next,
                controller: adminEmailCtrl,
                validator: (v) {
                  final email = (v ?? '').trim();
                  final effective = email.isNotEmpty
                      ? email
                      : generatedLogin(nameCtrl.text.trim());
                  if (effective == takenEmail) {
                    return HandoffStrings.emailTaken;
                  }
                  return email.isEmpty || email.contains('@')
                      ? null
                      : 'Geçerli bir e-posta adresi giriniz.';
                },
                autovalidateMode: AutovalidateMode.onUserInteraction,
                keyboardType: TextInputType.emailAddress,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Yönetici E-posta (isteğe bağlı)',
                  helperText:
                      'Boş bırakılırsa giriş adresi ${generatedLogin(nameCtrl.text)} olur.',
                  helperMaxLines: 3,
                  helperStyle: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                  labelStyle: TextStyle(
                    color: AppColors.textSecondary(context),
                  ),
                  filled: true,
                  fillColor: AppColors.card(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'add_site_admin_phone_field',
              TextFormField(
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => submitNewSite(ctx, setDialogState),
                controller: adminPhoneCtrl,
                keyboardType: TextInputType.phone,
                validator: (v) => validateTrMobile(v, required: false),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Yönetici Telefon (isteğe bağlı)',
                  labelStyle: TextStyle(
                    color: AppColors.textSecondary(context),
                  ),
                  filled: true,
                  fillColor: AppColors.card(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    ),
  );
}
