import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../components/issue_report_list.dart';
import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../components/announcement_composer_page.dart';
import '../../components/announcement_manage_page.dart';
import '../../components/app_fullscreen_page.dart';
import '../../design_system/sp_clipboard.dart';
import '../../design_system/sp_feedback.dart';
import '../../design_system/sp_share.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../dashboard_controller.dart';

/// Categories the backend accepts for resident issue reports. Keep in sync
/// with `ISSUE_REPORT_CATEGORIES` in `resident_request_service.rs`.
const List<String> kIssueReportCategories = [
  'Asansör',
  'Tesisat / Su',
  'Aydınlatma',
  'Otopark',
  'Diğer',
];

void showIssueReportDialog(
  BuildContext context,
  DashboardController controller,
) {
  String selectedCategory = 'Asansör';
  final descCtrl = TextEditingController();
  var submitting = false;

  AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlgState) => AppFullscreenPage(
        title: 'Yönetime Talep & Arıza',
        subtitle: 'Teknik ve idari bildirim formu',
        icon: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.accentCyan.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.build_circle_outlined,
            color: AppColors.accentCyan,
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
            ElevatedButton(
              onPressed: submitting
                  ? null
                  : () async {
                      setDlgState(() => submitting = true);
                      final result = await controller.submitIssueReport(
                        category: selectedCategory,
                        description: descCtrl.text,
                      );
                      if (!ctx.mounted) return;
                      final reference = result.reference;
                      if (reference == null) {
                        setDlgState(() => submitting = false);
                        SpToast.error(
                          ctx,
                          result.error ?? 'Talebiniz iletilemedi.',
                        );
                        return;
                      }
                      Navigator.pop(ctx);
                      SpToast.success(
                        context,
                        'Talebiniz #$reference numarasıyla site yönetimine iletildi.',
                      );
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
                'Talebi Gönder',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Arıza veya Talep Kategorisi',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kIssueReportCategories.map((cat) {
                final isSelected = selectedCategory == cat;
                return Semantics(
                  label: cat,
                  inMutuallyExclusiveGroup: true,
                  checked: isSelected,
                  onTap: () => setDlgState(() => selectedCategory = cat),
                  child: ExcludeSemantics(
                    child: ChoiceChip(
                      label: Text(
                        cat,
                        style: TextStyle(
                          fontSize: 12,
                          color: isSelected
                              ? Colors.white
                              : AppColors.textPrimary(context),
                        ),
                      ),
                      selected: isSelected,
                      selectedColor: AppColors.primaryFill,
                      backgroundColor: AppColors.card(context),
                      side: BorderSide(
                        color: isSelected
                            ? AppColors.primaryFill
                            : AppColors.border(context),
                      ),
                      onSelected: (_) =>
                          setDlgState(() => selectedCategory = cat),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text(
              'Açıklama',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            testId(
              'issue_report_description',
              TextFormField(
                key: const Key('issue_report_description'),
                textInputAction: TextInputAction.newline,
                controller: descCtrl,
                maxLines: 4,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  labelText: 'Açıklama',
                  helperText: 'En az 5 karakter girin.',
                  hintText: 'Sorunun yerini ve detayını kısaca yazın...',
                  hintStyle: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 13,
                  ),
                  filled: true,
                  fillColor: AppColors.card(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  contentPadding: const EdgeInsets.all(12),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.card(context),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Row(
                children: [
                  const Icon(
                    SpIcons.info,
                    size: 16,
                    color: AppColors.accentCyan,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Acil teknik durumlar için site görevlisini doğrudan arayabilirsiniz.',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Taleplerim',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            IssueReportList(unitId: controller.activeUnit.id),
          ],
        ),
      ),
    ),
  );
}

void showAnnouncementsDialog(
  BuildContext context,
  DashboardController controller,
) {
  unawaited(controller.fetchAnnouncements());
  AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: controller,
      builder: (ctx, _) => AppFullscreenPage(
        title: 'Site Duyuruları',
        subtitle: 'Yönetim kurulu güncel bilgilendirmeleri',
        icon: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.accentGreen.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.campaign_outlined,
            color: AppColors.accentGreen,
            size: 20,
          ),
        ),
        bottomBar: AppFullscreenPage.buildBottomBar(
          context: ctx,
          children: [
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
                AppStrings.close,
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        child: Column(
          children: [
            if (controller.announcements.isEmpty)
              testId(
                'site_announcement',
                _buildAnnouncementItem(
                  context,
                  tag: 'Site Duyurusu',
                  tagColor: AppColors.accentCyan,
                  title: 'Henüz site duyurusu yok',
                  date: '',
                  desc:
                      'Yönetim bir duyuru paylaştığında burada görüntülenecek.',
                ),
              )
            else
              for (final item in controller.announcements)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: testId(
                    'site_announcement',
                    _buildAnnouncementItem(
                      context,
                      tag: 'Site Duyurusu',
                      tagColor: AppColors.accentCyan,
                      title: item.title,
                      date: [
                        _formatAnnouncementDate(item.createdAt),
                        if (item.editedAt case final edited?)
                          'Düzenlendi ${_formatAnnouncementDate(edited)} '
                              '${edited.hour.toString().padLeft(2, '0')}:'
                              '${edited.minute.toString().padLeft(2, '0')}',
                      ].join(' · '),
                      desc: item.body,
                    ),
                  ),
                ),
          ],
        ),
      ),
    ),
  );
}

String _formatAnnouncementDate(DateTime? value) {
  if (value == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(value.day)}.${two(value.month)}.${value.year}';
}

void showCreateAnnouncementPage(
  BuildContext context,
  DashboardController controller,
) {
  AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) =>
        AnnouncementComposerPage(onSubmit: controller.createAnnouncement),
  );
}

void showManageAnnouncementsPage(
  BuildContext context,
  DashboardController controller,
) {
  final siteId = controller.currentManagedSite?.id;
  if (siteId == null) return;
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => AnnouncementManagePage(siteId: siteId),
    ),
  );
}

Widget _buildAnnouncementItem(
  BuildContext context, {
  required String tag,
  required Color tagColor,
  required String title,
  required String date,
  required String desc,
}) {
  return Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.border(context)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: tagColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: tagColor.withValues(alpha: 0.4)),
              ),
              child: Text(
                tag,
                style: TextStyle(
                  color: tagColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                date,
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        testId(
          'site_announcement_title',
          Text(
            title,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 6),
        testId(
          'site_announcement_body',
          Text(
            desc,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ),
      ],
    ),
  );
}

/// [launcher] opens the WhatsApp share link; tests inject a fake.
void showInviteDialog(
  BuildContext context,
  UnitInviteInfo invite, {
  SpUriLauncher? launcher,
}) {
  AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => AppFullscreenPage(
      title: invite.title,
      subtitle: 'Kapsam: ${invite.unitLabel} • ${invite.expiresAtStr}',
      subtitleMaxLines: 2,
      icon: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.accentOrange.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(Icons.share, color: AppColors.accentOrange, size: 20),
      ),
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: ctx,
        children: [
          testId(
            'btn_copy_invite_link',
            OutlinedButton(
              key: const Key('btn_copy_invite_link'),
              onPressed: () async {
                // The page stays open so the link can also be shared.
                // Invitation URLs are copied verbatim (no IBAN normalisation).
                await spCopyToClipboard(
                  ctx,
                  invite.inviteUrl,
                  successMessage: 'Davet linki kopyalandı!',
                );
              },
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                side: BorderSide(color: AppColors.border(context)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                'Linki Kopyala',
                style: TextStyle(
                  color: AppColors.primaryText(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          testId(
            'btn_share_invite_whatsapp',
            OutlinedButton.icon(
              key: const Key('btn_share_invite_whatsapp'),
              onPressed: () => spShareViaWhatsApp(
                context,
                AppStrings.inviteShareText(
                  invite.siteName,
                  invite.expiresAtStr,
                  invite.inviteUrl,
                ),
                launcher: launcher ?? defaultSpUriLauncher,
              ),
              icon: const Icon(Icons.chat_outlined, size: 18),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                side: BorderSide(color: AppColors.border(context)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              label: Text(
                'WhatsApp ile Paylaş',
                style: TextStyle(
                  color: AppColors.primaryText(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.card(context),
              foregroundColor: AppColors.textPrimary(context),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              AppStrings.close,
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: testId(
              'invite_link_text',
              SelectableText(
                invite.inviteUrl,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                  fontFamily: 'monospace',
                ),
              ),
              label: invite.inviteUrl,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.shield_outlined,
                  size: 18,
                  color: AppColors.accentOrange,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: testId(
                    'invite_security_notice',
                    Text(
                      invite.securityNotice,
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
