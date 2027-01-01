import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import '../../components/step_up_prompt.dart';
import '../../components/tr_formats.dart';
import '../../design_system/sp_feedback.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';

import '../dashboard_controller.dart';

Future<void> showEditSiteDialog(
  BuildContext context,
  DashboardController controller,
  TenantSiteItem site,
) {
  final nameCtrl = TextEditingController(text: site.name);
  final cityCtrl = TextEditingController(text: site.city);
  // The stored address ends with the city; show it only in its own field.
  final citySuffix = ', ${site.city}';
  final addressHasCity = site.address.endsWith(citySuffix);
  final addressCtrl = TextEditingController(
    text: addressHasCity
        ? site.address.substring(0, site.address.length - citySuffix.length)
        : site.address,
  );
  final adminNameCtrl = TextEditingController(text: site.adminName);
  final adminEmailCtrl = TextEditingController(text: site.adminEmail);
  final adminPhoneCtrl = TextEditingController(text: site.adminPhone);
  final blocksCtrl = TextEditingController(text: site.blocks.join(', '));
  String selectedStatus = site.status;
  String selectedPlanType = site.planType;
  final planCodes = {
    for (final plan in TenantPlanType.values) plan.code,
    site.planType,
  };

  var saving = false;
  String? emailRefusal;

  Future<void> submitSiteChanges(
    BuildContext ctx,
    StateSetter setDialogState,
  ) async {
    final siteName = nameCtrl.text.trim();
    final adminName = adminNameCtrl.text.trim();
    // A site without a manager stays editable with the manager fields left blank.
    if (siteName.isEmpty || (adminName.isEmpty && site.adminName.isNotEmpty)) {
      SpToast.error(
        context,
        'Lütfen Site Adı ve Yönetici Ad Soyad alanlarını doldurunuz.',
      );
      return;
    }
    final emailError = validatePersonEmail(
      adminEmailCtrl.text,
      required: false,
    );
    if (emailError != null) {
      SpToast.error(context, emailError);
      return;
    }
    final phoneError = validateTrMobile(adminPhoneCtrl.text, required: false);
    if (phoneError != null) {
      SpToast.error(context, phoneError);
      return;
    }
    final rawBlocks = blocksCtrl.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final blocks = rawBlocks.isNotEmpty ? rawBlocks : site.blocks;
    final city = cityCtrl.text.trim().isEmpty
        ? site.city
        : cityCtrl.text.trim();
    final address = addressCtrl.text.trim();
    final newEmail = adminEmailCtrl.text.trim();
    if (newEmail.isNotEmpty && newEmail != site.adminEmail.trim()) {
      final confirmed = await showSpConfirmDialog(
        ctx,
        title: 'Yönetici e-postası değiştirilsin mi?',
        message:
            'Eski e-posta: ${site.adminEmail.trim()}\nYeni e-posta: $newEmail\n\nGiriş kimliği değişecek.',
        confirmLabel: 'E-postayı değiştir',
        confirmKey: 'confirm_manager_email_change',
      );
      if (!confirmed || !ctx.mounted) return;
    }
    if (saving) return;
    setDialogState(() => saving = true);
    final saved = await controller.updateSite(
      siteId: site.id,
      name: siteName,
      city: city,
      address: address,
      adminName: adminName,
      adminEmail: adminEmailCtrl.text.trim(),
      adminPhone: adminPhoneCtrl.text.trim(),
      status: selectedStatus,
      planType: selectedPlanType,
      blocks: blocks,
    );
    if (!ctx.mounted) return;
    setDialogState(() => saving = false);
    if (saved) {
      Navigator.pop(ctx);
      return;
    }
    // The form stays open with everything typed; an e-mail refusal sits on its field.
    final reason = controller.lastSiteUpdateError ?? '';
    final lower = reason.toLowerCase();
    if (lower.contains('e-posta') || lower.contains('email')) {
      setDialogState(() => emailRefusal = reason);
    } else {
      SpToast.error(
        ctx,
        reason.isEmpty
            ? '${site.name} bilgileri kaydedilemedi.'
            : reason,
      );
    }
  }

  return AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AppFullscreenPage(
        title: '${site.name} Bilgilerini Düzenle',
        subtitle: 'Site yapılandırması, yönetici iletişim ve blok ayarları',
        icon: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.accentGreen.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.edit_note,
            color: AppColors.accentGreen,
            size: 20,
          ),
        ),
        bottomBar: AppFullscreenPage.buildBottomBar(
          context: ctx,
          children: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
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
              'btn_save_site_edit',
              ElevatedButton(
                key: const Key('btn_save_site_edit'),
                onPressed: saving
                    ? null
                    : () => submitSiteChanges(ctx, setDialogState),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.successFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text(
                        'Değişiklikleri Kaydet',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
              ),
            ),
          ],
        ),
        child: Column(
          children: [
            testId(
              'edit_site_totals',
              Container(
                key: const Key('edit_site_totals'),
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border(context)),
                ),
                child: Text(
                  'Daire: ${site.totalUnits} · '
                  'Tahakkuk: ${formatTry(site.monthlyCollectionVolume)} · '
                  'Tahsilat: ${formatTry(site.collectedAmount)} · '
                  'Gecikmiş: ${formatTry(site.overdueAmount)}',
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 12,
                  ),
                ),
              ),
            ),
            testId(
              'edit_site_name_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                key: const Key('edit_site_name_field'),
                controller: nameCtrl,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Site / Proje Adı',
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
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value:
                        [
                          'ACTIVE',
                          'TRIAL',
                          'SUSPENDED',
                        ].contains(selectedStatus)
                        ? selectedStatus
                        : 'ACTIVE',
                    items: const [
                      DropdownMenuItem(value: 'ACTIVE', child: Text('Aktif')),
                      DropdownMenuItem(value: 'TRIAL', child: Text('Deneme')),
                      DropdownMenuItem(
                        value: 'SUSPENDED',
                        child: Text('Askıda'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null)
                        setDialogState(() => selectedStatus = val);
                    },
                    decoration: InputDecoration(
                      labelText: 'Durum',
                      labelStyle: TextStyle(
                        color: AppColors.textSecondary(context),
                      ),
                      filled: true,
                      fillColor: AppColors.card(context),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    dropdownColor: AppColors.card(context),
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: selectedPlanType,
                    items: [
                      for (final code in planCodes)
                        DropdownMenuItem(
                          value: code,
                          child: Text(TenantPlanType.labelFor(code)),
                        ),
                    ],
                    onChanged: (val) {
                      if (val != null)
                        setDialogState(() => selectedPlanType = val);
                    },
                    decoration: InputDecoration(
                      labelText: 'Paket / Plan',
                      labelStyle: TextStyle(
                        color: AppColors.textSecondary(context),
                      ),
                      filled: true,
                      fillColor: AppColors.card(context),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    dropdownColor: AppColors.card(context),
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            testId(
              'edit_site_city_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                key: const Key('edit_site_city_field'),
                controller: cityCtrl,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Şehir',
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
              'edit_site_address_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                key: const Key('edit_site_address_field'),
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
              'edit_site_blocks_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                key: const Key('edit_site_blocks_field'),
                controller: blocksCtrl,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText:
                      'Bloklar (Virgülle ayırarak giriniz: A Blok, B Blok)',
                  helperText: 'Sitede yer alan blokları belirleyin.',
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
                    color: AppColors.accentGreen,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'edit_site_admin_name_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                key: const Key('edit_site_admin_name_field'),
                controller: adminNameCtrl,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Yönetici Ad Soyad',
                  hintText: AppStrings.managerNameHint,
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
              'edit_site_admin_email_field',
              TextFormField(
                textInputAction: TextInputAction.next,
                key: const Key('edit_site_admin_email_field'),
                controller: adminEmailCtrl,
                onChanged: (_) {
                  if (emailRefusal != null) {
                    setDialogState(() => emailRefusal = null);
                  }
                },
                validator: (v) => validatePersonEmail(v, required: false),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                keyboardType: TextInputType.emailAddress,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Yönetici E-posta',
                  errorText: emailRefusal,
                  errorMaxLines: 3,
                  hintText: AppStrings.emailHint,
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
              'edit_site_admin_phone_field',
              TextFormField(
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => submitSiteChanges(ctx, setDialogState),
                key: const Key('edit_site_admin_phone_field'),
                controller: adminPhoneCtrl,
                keyboardType: TextInputType.phone,
                validator: (v) => validateTrMobile(v, required: false),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Yönetici Telefon',
                  hintText: AppStrings.phoneHint,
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
          ],
        ),
      ),
    ),
  );
}

void confirmDeleteSite(
  BuildContext context,
  DashboardController controller,
  TenantSiteItem site,
) {
  if (site.hasActions) {
    AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => AppFullscreenPage(
        title: 'Site Silinemez',
        subtitle: 'KMK mevzuatı ve veri bütünlüğü uyarısı',
        icon: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.orangeAccent.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.warning_amber_rounded,
            color: Colors.orangeAccent,
            size: 20,
          ),
        ),
        bottomBar: AppFullscreenPage.buildBottomBar(
          context: ctx,
          children: [
            testId(
              'btn_ack_delete_blocked',
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Anladım',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
        child: Text(
          '${site.name} sitesine ait aktif daireler (${site.totalUnits}) veya finansal tahsilat hareketleri bulunmaktadır. KMK mevzuatı ve veri bütünlüğü gereği işlem kaydı bulunan siteler silinemez.',
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 13,
            height: 1.5,
          ),
        ),
      ),
    );
    return;
  }

  AppFullscreenPage.push<bool>(
    context: context,
    builder: (_) => _DeleteSitePage(site: site),
  ).then((confirmed) {
    if (confirmed == true && context.mounted) {
      controller.deleteSite(site.id);
    }
  });
}

/// Irreversible deletion: the administrator types the site name to confirm.
class _DeleteSitePage extends StatefulWidget {
  final TenantSiteItem site;

  const _DeleteSitePage({required this.site});

  @override
  State<_DeleteSitePage> createState() => _DeleteSitePageState();
}

class _DeleteSitePageState extends State<_DeleteSitePage> {
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _confirm() {
    final typed = _name.text.trim();
    if (typed == widget.site.name.trim()) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _error = typed.isEmpty
          ? 'Onaylamak için site adını yazın.'
          : 'Yazdığınız ad site adıyla eşleşmiyor.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final site = widget.site;
    final manager = site.adminName.isEmpty ? site.adminEmail : site.adminName;
    final blocks = site.blocks.isEmpty ? '' : ' (${site.blocks.join(', ')})';
    final created = site.createdAt;
    final createdLabel = created == null
        ? null
        : 'Oluşturma: ${trDayInTurkey(created.toIso8601String())}';
    final identity = [
      if (site.city.isNotEmpty) site.city,
      if (site.adminName.isNotEmpty) 'Yönetici: ${site.adminName}',
      if (createdLabel != null) createdLabel,
      if (site.adminEmail.isNotEmpty) site.adminEmail,
    ].join(' · ');
    final affected = [
      '• Site kaydı: ${site.name}',
      '• Bloklar ve site ayarları$blocks',
      if (manager.isNotEmpty)
        '• Yönetici hesabı devre dışı bırakılır: $manager'
      else
        '• Bu siteye bağlı kullanıcı hesapları devre dışı bırakılır',
    ].join('\n');
    return AppFullscreenPage(
      title: 'Siteyi Sil',
      icon: const Icon(SpIcons.deleteForever, color: AppColors.accentRed),
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          testId(
            'btn_confirmation_cancel',
            OutlinedButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text(AppStrings.cancel),
            ),
          ),
          testId(
            'btn_confirmation_confirm',
            ElevatedButton(
              key: const Key('btn_confirmation_confirm'),
              onPressed: _confirm,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.dangerFill,
                foregroundColor: Colors.white,
              ),
              child: const Text('Evet, Sil'),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Bu sitede tahakkuk veya tahsilat kaydı yok.'
            '${identity.isEmpty ? '' : '\n$identity'}',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${site.name} platformdan silinecek. Bu işlem geri alınamaz.\n\nEtkilenecekler:\n$affected',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 13,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          testId(
            'delete_site_confirm_field',
            TextField(
              key: const Key('delete_site_confirm_field'),
              controller: _name,
              onSubmitted: (_) => _confirm(),
              decoration: InputDecoration(
                // A label is cut to one line; the name to type must stay whole.
                labelText: 'Onay için site adını yazın',
                helperText: site.name,
                helperMaxLines: 3,
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void confirmResetAdminPassword(
  BuildContext context,
  DashboardController controller,
  TenantSiteItem site, {
  AuthSecurityRepository? stepUpRepository,
}) {
  AppFullscreenPage.pushConfirmation(
    context: context,
    title: 'Geçici Şifre Yenile',
    message:
        '${site.name} yöneticisi ${site.adminName} (${site.adminEmail}) için yeni bir geçici yönetim şifresi üretilecektir.\n\nMevcut şifre geçersiz kılınır ve yönetici sisteme girdiğinde yeni şifre belirlemeye yönlendirilir.\n\nOnaylıyor musunuz?',
    confirmLabel: 'Şifreyi Yenile',
    cancelLabel: AppStrings.cancel,
    confirmColor: AppColors.accentCyan,
    icon: Icons.lock_reset,
    iconColor: AppColors.accentCyan,
  ).then((confirmed) async {
    if (confirmed != true || !context.mounted) return;
    Future<bool> verify() => showStepUpPrompt(
      context,
      reason: 'Yönetici şifresini yenilemek için şifrenizi doğrulayın.',
      repository: stepUpRepository,
    );
    // The server always demands step-up here: ask first instead of collecting a 403.
    // Offline test mode has no server to verify against.
    if (!controller.isTestMode || stepUpRepository != null) {
      if (!await verify() || !context.mounted) return;
    }
    final reset = await controller.resetSiteManagerPassword(site.id);
    if (reset || !controller.siteAdminResetNeedsStepUp || !context.mounted)
      return;
    // The verification can expire between the prompt and the request.
    if (await verify()) await controller.resetSiteManagerPassword(site.id);
  });
}
