import 'package:flutter/material.dart';
import 'package:sitepulse/ui/design_system/sp_clipboard.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';

import '../../l10n/app_strings.dart';
import '../../testing/test_id.dart';
import '../dashboard/dashboard_controller.dart';
import 'sp_dialog_pages.dart';

/// Card component allowing homeowners to see their automated payment
/// matching criteria (Virtual IBAN, registered sender IBANs, payer names, and description format)
/// and modify them at will.
class UnitMatchingCriteriaCard extends StatefulWidget {
  final DashboardController controller;
  final bool compact;
  final bool showVirtualIban;

  const UnitMatchingCriteriaCard({
    super.key,
    required this.controller,
    this.compact = false,
    this.showVirtualIban = true,
  });

  @override
  State<UnitMatchingCriteriaCard> createState() =>
      _UnitMatchingCriteriaCardState();
}

class _UnitMatchingCriteriaCardState extends State<UnitMatchingCriteriaCard> {
  bool get _isTenant => widget.controller.userRole == UserRole.homeResident;

  /// The unit's payer IBANs and names steer bank matching; only the owner and the
  /// manager may change them (person module S6, `UNIT_PAYMENT_PROFILE_MANAGE`).
  bool get _canEditPaymentProfile => !_isTenant;

  /// Tenants should only see their own name as a payer name, never the owner's.
  List<String> _visiblePayerNames(List<String> registeredPayerNames) {
    if (!_isTenant) return registeredPayerNames;
    final ownName = widget.controller.userSession.fullName.trim();
    if (ownName.isEmpty) return const <String>[];
    final ownKey = foldTurkish(ownName);
    return registeredPayerNames
        .where((name) => foldTurkish(name.trim()) == ownKey)
        .toList();
  }

  void _showAddIbanDialog(BuildContext context) {
    final ibanController = TextEditingController(text: 'TR');
    final labelController = TextEditingController();
    final bankController = TextEditingController();

    showSpPage<Object?>(
      context: context,
      builder: (dialogCtx) {
        final isDark = AppColors.isDark(dialogCtx);
        void saveSenderIban() {
          final rawIban = ibanController.text.trim();
          if (rawIban.length < 15) {
            SpToast.error(context, 'Lütfen geçerli bir IBAN giriniz.');
            return;
          }
          widget.controller.addSenderIbanToUnit(
            iban: rawIban,
            label: labelController.text.trim().isNotEmpty
                ? labelController.text.trim()
                : null,
            bankName: bankController.text.trim().isNotEmpty
                ? bankController.text.trim()
                : null,
          );
          Navigator.pop(dialogCtx);
          SpToast.success(context, 'Gönderici IBAN başarıyla kaydedildi!');
        }

        return SpDialogPage(
          backgroundColor: isDark
              ? AppColors.darkSurface
              : AppColors.lightSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 460),
            padding: const EdgeInsets.all(22),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.accentCyan.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.account_balance,
                          color: AppColors.accentCyan,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Yeni Gönderici IBAN Ekle',
                          style: TextStyle(
                            color: AppColors.textPrimary(dialogCtx),
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Kendi bankanızdan site genel IBAN\'ına yapacağınız transferlerde açıklama boş olsa bile bu IBAN sayesinde ödemeniz dairenizle eşleşir.',
                    style: TextStyle(
                      color: AppColors.textSecondary(dialogCtx),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // IBAN Input
                  TextFormField(
                    textInputAction: TextInputAction.next,
                    controller: ibanController,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      color: AppColors.textPrimary(dialogCtx),
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Gönderici IBAN',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText: 'TR00 0000 0000 0000 0000 0000 00',
                      filled: true,
                      fillColor: isDark
                          ? AppColors.lightTextPrimary
                          : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: AppColors.border(dialogCtx),
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Label Input
                  TextFormField(
                    textInputAction: TextInputAction.next,
                    controller: labelController,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textPrimary(dialogCtx),
                    ),
                    decoration: InputDecoration(
                      labelText: 'Hesap Tanımı / Etiketi (Opsiyonel)',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText: 'Örn: İş Bankası Maaş Hesabım',
                      filled: true,
                      fillColor: isDark
                          ? AppColors.lightTextPrimary
                          : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: AppColors.border(dialogCtx),
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Bank Name Input
                  TextFormField(
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => saveSenderIban(),
                    controller: bankController,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textPrimary(dialogCtx),
                    ),
                    decoration: InputDecoration(
                      labelText: 'Banka Adı (Opsiyonel)',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText: 'Örn: Türkiye İş Bankası',
                      filled: true,
                      fillColor: isDark
                          ? AppColors.lightTextPrimary
                          : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: AppColors.border(dialogCtx),
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Actions
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(dialogCtx),
                          child: const Text(AppStrings.cancel),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: saveSenderIban,
                          icon: const Icon(Icons.check, size: 16),
                          label: const Text(AppStrings.save),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryFill,
                            foregroundColor: Colors.black87,
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showEditPayerNamesDialog(
    BuildContext context,
    List<String> currentNames,
  ) {
    final names = List<String>.from(currentNames);
    final nameController = TextEditingController();

    showSpPage<Object?>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final isDark = AppColors.isDark(ctx);
            void addPayerName() {
              final text = nameController.text.trim();
              if (text.isNotEmpty && !names.contains(text)) {
                setDialogState(() {
                  names.add(text);
                  nameController.clear();
                });
              }
            }

            return SpDialogPage(
              backgroundColor: isDark
                  ? AppColors.darkSurface
                  : AppColors.lightSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 460),
                padding: const EdgeInsets.all(22),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              runSpacing: 4,
                              children: [
                                const Icon(
                                  Icons.badge_outlined,
                                  color: AppColors.accentGreen,
                                  size: 22,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Kayıtlı Gönderen İsimleri',
                                  style: TextStyle(
                                    color: AppColors.textPrimary(ctx),
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Bu isimlerden yapılan havale ve FAST transferleri otomatik olarak dairenizle eşleştirilir.',
                        style: TextStyle(
                          color: AppColors.textSecondary(ctx),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Existing Name Chips
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: names.map((name) {
                          return Chip(
                            backgroundColor: AppColors.accentGreen.withValues(
                              alpha: 0.12,
                            ),
                            side: BorderSide(
                              color: AppColors.accentGreen.withValues(
                                alpha: 0.3,
                              ),
                            ),
                            label: Text(
                              name,
                              style: TextStyle(
                                color: AppColors.successText(context),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            deleteIcon: const Icon(
                              SpIcons.close,
                              size: 14,
                              color: AppColors.accentGreen,
                            ),
                            onDeleted: () {
                              setDialogState(() {
                                names.remove(name);
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),

                      // Add new name field
                      Row(
                        children: [
                          Expanded(
                            child: testId(
                              'payer_name_input',
                              TextFormField(
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => addPayerName(),
                                controller: nameController,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textPrimary(ctx),
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Gönderen adı',
                                  floatingLabelBehavior:
                                      FloatingLabelBehavior.always,
                                  hintText: 'Ad Soyad (Örn: Fatma Yılmaz)',
                                  filled: true,
                                  fillColor: isDark
                                      ? AppColors.lightTextPrimary
                                      : const Color(0xFFF8FAFC),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(
                                      color: AppColors.border(ctx),
                                    ),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          testId(
                            'btn_add_payer_name',
                            ElevatedButton(
                              onPressed: addPayerName,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.successFill,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text('Ekle'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),

                      // Action Buttons
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text(AppStrings.cancel),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: testId(
                              'btn_save_payer_names',
                              ElevatedButton.icon(
                                onPressed: () {
                                  widget.controller.updateUnitPayerNames(
                                    names: names,
                                  );
                                  Navigator.pop(ctx);
                                  SpToast.success(
                                    context,
                                    'Gönderen isimleri başarıyla güncellendi!',
                                  );
                                },
                                icon: const Icon(Icons.check, size: 16),
                                label: const Text(AppStrings.save),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.successFill,
                                  foregroundColor: Colors.white,
                                  textStyle: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _confirmDeleteIban(BuildContext context, RegisteredSenderIban ibanItem) {
    showSpPage<Object?>(
      context: context,
      builder: (dialogCtx) => SpAlertPage(
        backgroundColor: AppColors.surface(dialogCtx),
        title: const Text('IBAN Tanımını Kaldır'),
        content: Text(
          '${ibanItem.formattedIban} nolu IBAN tanımını kaldırmak istediğinize emin misiniz? Gelecekte bu hesaptan yapılacak açıklaması boş transferler otomatik eşleşmeyebilir.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text(AppStrings.cancel),
          ),
          ElevatedButton(
            onPressed: () {
              widget.controller.deleteSenderIbanFromUnit(
                iban: ibanItem.senderIban,
              );
              Navigator.pop(dialogCtx);
              SpToast.success(context, 'Gönderici IBAN başarıyla kaldırıldı.');
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerFill,
              foregroundColor: Colors.white,
            ),
            child: const Text('Kaldır'),
          ),
        ],
      ),
    );
  }

  /// Copies [text] exactly as shown (descriptions keep their spaces).
  Future<void> _copyToClipboard(
    BuildContext context,
    String text,
    String label,
  ) => spCopyToClipboard(
    context,
    text,
    successMessage: '$label panoya kopyalandı!',
  );

  @override
  Widget build(BuildContext context) {
    final criteria = widget.controller.matchingCriteria;
    final isDark = AppColors.isDark(context);

    if (criteria == null) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.accentCyan.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.tune,
                        color: AppColors.accentCyan,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ödeme Eşleşme Tercihlerim',
                          style: TextStyle(
                            color: AppColors.textPrimary(context),
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${unitLabel(criteria.block, criteria.unitNumber)} • Otomatik Eşleşme Kriterleri',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.accentGreen.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.accentGreen.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      color: AppColors.accentGreen,
                      size: 12,
                    ),
                    SizedBox(width: 4),
                    Text(
                      'Aktif',
                      style: TextStyle(
                        color: AppColors.successText(context),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 1. Dedicated Virtual IBAN (Priority 1)
          if (widget.showVirtualIban) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.lightTextPrimary
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.accentCyan.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final compact =
                          constraints.maxWidth < 520 ||
                          MediaQuery.textScalerOf(context).scale(1) > 1.3;
                      final title = Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          const Icon(
                            Icons.flash_on,
                            color: AppColors.accentCyan,
                            size: 16,
                          ),
                          Text(
                            'Daireme Özel Sanal IBAN (1. Öncelik)',
                            style: TextStyle(
                              color: AppColors.textPrimary(context),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      );
                      final badge = Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accentCyan.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '%100 Güvenli',
                          style: TextStyle(
                            color: AppColors.primaryText(context),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      );
                      return compact
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                title,
                                const SizedBox(height: AppSpacing.xs),
                                badge,
                              ],
                            )
                          : Row(
                              children: [
                                Expanded(child: title),
                                const SizedBox(width: AppSpacing.sm),
                                badge,
                              ],
                            );
                    },
                  ),
                  const SizedBox(height: 6),
                  if ((criteria.virtualIban ?? '').trim().isEmpty)
                    Text(
                      'Sanal IBAN henüz tahsis edilmedi',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            criteria.virtualIban!,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primaryText(context),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.copy,
                            size: 16,
                            color: AppColors.accentCyan,
                          ),
                          tooltip: 'IBAN Kopyala',
                          onPressed: () =>
                              spCopyIban(context, criteria.virtualIban!),
                        ),
                      ],
                    ),
                  if ((criteria.virtualIban ?? '').trim().isNotEmpty)
                    Text(
                      'Bu IBAN\'a yapılan tüm ödemeler açıklama boş olsa bile doğrudan dairenizle eşleşir.',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // 2. Remembered Sender IBANs (Priority 2)
          LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth < 520 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.3;
              final title = Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  const Icon(
                    Icons.credit_card,
                    size: 16,
                    color: AppColors.accentOrange,
                  ),
                  Text(
                    'Kayıtlı Gönderici IBAN\'larım (${criteria.rememberedIbans.length})',
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              );
              final addButton = _canEditPaymentProfile
                  ? TextButton.icon(
                      onPressed: () => _showAddIbanDialog(context),
                      icon: const Icon(
                        Icons.add,
                        size: 14,
                        color: AppColors.accentOrange,
                      ),
                      label: Text(
                        'Yeni IBAN Ekle',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.warningText(context),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    )
                  : const SizedBox.shrink();
              return compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        if (_canEditPaymentProfile)
                          Align(
                            alignment: Alignment.centerRight,
                            child: addButton,
                          ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: title),
                        if (_canEditPaymentProfile) addButton,
                      ],
                    );
            },
          ),
          const SizedBox(height: 4),
          if (criteria.rememberedIbans.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF1E293B)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    SpIcons.info,
                    size: 16,
                    color: AppColors.textSecondary(context),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Henüz kayıtlı gönderici IBAN\'ınız yok. Sık kullandığınız banka hesabınızı ekleyerek genel site IBAN\'ına yapılan ödemelerde otomatik eşleşme sağlayabilirsiniz.',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            ...criteria.rememberedIbans.map((ibanItem) {
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.lightTextPrimary
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border(context)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.account_balance_wallet,
                      size: 16,
                      color: AppColors.accentOrange,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SelectableText(
                            ibanItem.formattedIban,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          if (ibanItem.label != null ||
                              ibanItem.bankName != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              [ibanItem.label, ibanItem.bankName]
                                  .where((s) => s != null && s.isNotEmpty)
                                  .join(' • '),
                              style: TextStyle(
                                color: AppColors.textSecondary(context),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (_canEditPaymentProfile)
                      IconButton(
                        icon: const Icon(
                          SpIcons.delete,
                          size: 16,
                          color: AppColors.accentRed,
                        ),
                        tooltip: 'IBAN\'ı Kaldır',
                        onPressed: () => _confirmDeleteIban(context, ibanItem),
                      ),
                  ],
                ),
              );
            }),
          const SizedBox(height: 12),

          // 3. Registered Payer Names & Description Rule
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: [
                    const Icon(
                      Icons.person_pin_outlined,
                      size: 16,
                      color: AppColors.accentGreen,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _isTenant
                          ? AppStrings.registeredPayerNameLabel
                          : AppStrings.registeredPayerNameOwnerLabel,
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              if (_canEditPaymentProfile)
                testId(
                  'btn_edit_payer_names',
                  TextButton.icon(
                    onPressed: () => _showEditPayerNamesDialog(
                      context,
                      criteria.registeredPayerNames,
                    ),
                    icon: const Icon(
                      SpIcons.edit,
                      size: 13,
                      color: AppColors.accentGreen,
                    ),
                    label: Text(
                      'Düzenle',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.successText(context),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: _visiblePayerNames(criteria.registeredPayerNames).map((
              name,
            ) {
              return Chip(
                backgroundColor: AppColors.accentGreen.withValues(alpha: 0.08),
                side: BorderSide(
                  color: AppColors.accentGreen.withValues(alpha: 0.25),
                ),
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                label: Text(
                  name,
                  style: TextStyle(
                    color: AppColors.successText(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),

          // 4. Recommended Description Hint
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF131D2E) : const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.blue.withValues(alpha: 0.25)),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact =
                    constraints.maxWidth < 520 ||
                    MediaQuery.textScalerOf(context).scale(1) > 1.3;
                final description = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Genel Site IBAN\'ına Gönderim Açıklama Kuralı',
                      style: TextStyle(
                        color: Colors.blueAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Farklı bir banka hesabından site genel IBAN\'ına transfer yaparken açıklamaya "${criteria.recommendedDescription}" yazmanız eşleşme için yeterlidir.',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                );
                final copyButton = buttonSemantics(
                  child: InkWell(
                    onTap: () => _copyToClipboard(
                      context,
                      criteria.recommendedDescription,
                      'Açıklama Metni',
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.blueAccent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.copy, size: 12, color: Colors.blueAccent),
                          SizedBox(width: 4),
                          Text(
                            AppStrings.copy,
                            style: TextStyle(
                              color: Colors.blueAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
                const icon = Icon(
                  SpIcons.info,
                  color: Colors.blueAccent,
                  size: 18,
                );
                return compact
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              icon,
                              const SizedBox(width: 10),
                              Expanded(child: description),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Align(
                            alignment: Alignment.centerRight,
                            child: copyButton,
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          icon,
                          const SizedBox(width: 10),
                          Expanded(child: description),
                          const SizedBox(width: AppSpacing.sm),
                          copyButton,
                        ],
                      );
              },
            ),
          ),
        ],
      ),
    );
  }
}
