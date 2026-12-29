import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tonal_button.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';
import '../../../../l10n/app_strings.dart';
import '../../../dashboard/dashboard_controller.dart';
import '../../../design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../../../components/sp_dialog_pages.dart';
import '../../../components/step_up_prompt.dart';

/// Opens the full-screen dialog to define or change the active site bank account.
void showChangeBankAccountDialog(
  BuildContext context,
  DashboardController controller,
) {
  _showChangeBankAccountDialog(context, controller);
}

/// How statement matching works, and which bank account statements come from.
class ReconciliationAccountSection extends StatelessWidget {
  final DashboardController controller;

  const ReconciliationAccountSection({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Info Card
        Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.flash_on, color: AppColors.accentCyan, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sıfır Onaylı Akıllı Eşleştirici',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: Theme.of(context)
                            .textTheme
                            .bodyMedium!
                            .fontSize,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Banka internet şubenizden indirdiğiniz hareketleri yapıştırın. Sistem blok, daire no ve sakin adını analiz ederek aidat borçlarını eşleştirir.',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: Theme.of(context)
                            .textTheme
                            .bodySmall!
                            .fontSize,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),
        // 1b. Active Bank Account Configuration Card (STORY-08-01)
        Builder(
          builder: (ctx) {
            final activeAccount = controller.siteBankAccount;
            if (activeAccount == null) {
              return SpGuidanceCard(
                icon: Icons.account_balance_outlined,
                title: AppStrings.noBankAccountTitle,
                message: AppStrings.noBankAccountMessage,
                tone: SpTone.info,
                tonedBorder: true,
                action: SpTonalButton(
                  id: 'reconciliation_add_bank_account_btn',
                  label: AppStrings.addBankAccount,
                  icon: Icons.add,
                  tone: SpTone.info,
                  onPressed: () => showChangeBankAccountDialog(context, controller),
                ),
              );
            }
            final bankName = activeAccount.bankName;
            final iban = activeAccount.iban;
            final holder = activeAccount.accountHolder;
            final formatStr = activeAccount.statementFormat;

            Color formatColor = AppColors.accentGreen;
            if (formatStr == 'CSV') formatColor = AppColors.accentCyan;
            if (formatStr == 'MT940')
              formatColor = const Color(0xFFA855F7); // purple

            return Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.accentCyan.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.sm),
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Text(
                                  bankName,
                                  style: TextStyle(
                                    color: AppColors.textPrimary(context),
                                    fontSize: Theme.of(context)
                                        .textTheme
                                        .bodyMedium!
                                        .fontSize,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: formatColor.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: formatColor.withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Text(
                                    'Format: $formatStr',
                                    style: TextStyle(
                                      color: formatColor,
                                      fontSize: Theme.of(context)
                                          .textTheme
                                          .bodySmall!
                                          .fontSize,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'IBAN: $iban • $holder',
                              style: TextStyle(
                                color: AppColors.textSecondary(context),
                                fontSize: Theme.of(context)
                                    .textTheme
                                    .bodySmall!
                                    .fontSize,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () => showChangeBankAccountDialog(context, controller),
                        icon: const Icon(SpIcons.edit, size: 13),
                        label: Text(
                          'Değiştir',
                          style: TextStyle(
                            fontSize: Theme.of(context)
                                .textTheme
                                .bodySmall!
                                .fontSize,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.accentCyan,
                          side: BorderSide(
                            color: AppColors.accentCyan.withValues(alpha: 0.5),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: 6,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.chip),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Tek aktif banka hesabı kuralı geçerlidir. Banka değiştirildiğinde yeni bankanın ekstre formatı otomatik olarak izinli hale gelir.',
                    style: TextStyle(
                      color: AppColors.textSecondary(context)
                          .withValues(alpha: 0.7),
                      fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
            );
          },
        ),

        if (controller.bankStatementError != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.accentRed.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadius.control),
              border: Border.all(
                color: AppColors.accentRed.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.accentRed,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    controller.bankStatementError!,
                    style: TextStyle(
                      color: AppColors.dangerText(context),
                      fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: AppStrings.close,
                  icon: const Icon(
                    SpIcons.close,
                    color: AppColors.accentRed,
                    size: 16,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () => controller.clearBankStatementError(),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),
      ],
    );
  }
}

void _showChangeBankAccountDialog(
  BuildContext context,
  DashboardController controller,
) {
    final isDark = AppColors.isDark(context);
    final currentAccount = controller.siteBankAccount;
    SupportedBank selectedBank =
        currentAccount?.supportedBank ?? SupportedBank.kuveytTurk;
    final ibanController = TextEditingController(
      text: currentAccount?.iban ?? '',
    );
    final holderController = TextEditingController(
      text: currentAccount?.accountHolder ?? '',
    );
    String? dialogError;

    showSpPage<Object?>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            Future<void> saveBankAccount() async {
              // Checked here so the password is never asked for a bad IBAN.
              final ibanError = validateBankIban(
                ibanController.text,
                eftCode: selectedBank.eftCode,
                bankName: selectedBank.displayName,
              );
              if (ibanError != null) {
                setDialogState(() => dialogError = ibanError);
                return;
              }
              final success = controller.configureBankAccount(
                bankCode: selectedBank.code,
                iban: ibanController.text,
                accountHolder: holderController.text,
              );
              if (!success) {
                setDialogState(() {
                  dialogError = controller.bankStatementError;
                });
                return;
              }
              await controller.bankAccountSync;
              if (controller.bankAccountNeedsStepUp && dialogCtx.mounted) {
                // Changing the bank account is a sensitive action: verify the password, then save once more.
                final verified = await showStepUpPrompt(
                  dialogCtx,
                  reason: 'Banka hesabını değiştiriyorsunuz. Devam etmek için şifrenizi doğrulayın.',
                );
                if (verified) {
                  await controller.retryBankAccountSync();
                  if (controller.bankAccountNeedsStepUp) {
                    controller.revertBankAccount('Şifre doğrulaması yetmedi. Banka hesabı değiştirilmedi.');
                  }
                } else {
                  controller.revertBankAccount('Şifre doğrulanmadı. Banka hesabı değiştirilmedi.');
                }
              }
              if (!dialogCtx.mounted) return;
              if (controller.bankStatementError != null) {
                setDialogState(() {
                  dialogError = controller.bankStatementError;
                });
                return;
              }
              Navigator.of(dialogCtx).pop();

              SpToast.success(
                context,
                'Banka hesabı ${selectedBank.displayName} olarak güncellendi. Yeni ekstre formatı: ${selectedBank.statementFormat}',
              );
            }

            return SpDialogPage(
              backgroundColor: isDark
                  ? AppColors.darkSurface
                  : AppColors.lightSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.card),
              ),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 480),
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(AppSpacing.sm),
                            decoration: BoxDecoration(
                              color: AppColors.accentCyan.withValues(
                                alpha: 0.15,
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.account_balance,
                              color: AppColors.accentCyan,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Site Banka Hesabı Tanımla',
                                  style: TextStyle(
                                    color: AppColors.textPrimary(context),
                                    fontSize: Theme.of(context)
                                        .textTheme
                                        .bodyLarge!
                                        .fontSize,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  'Banka seçimine göre ekstre formatı otomatik belirlenir',
                                  style: TextStyle(
                                    color: AppColors.textSecondary(context),
                                    fontSize: Theme.of(context)
                                        .textTheme
                                        .bodySmall!
                                        .fontSize,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      // Bank Selector
                      Text(
                        'Banka Seçimi',
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: Theme.of(context)
                              .textTheme
                              .bodySmall!
                              .fontSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.lightTextPrimary
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border(context)),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<SupportedBank>(
                            value: selectedBank,
                            isExpanded: true,
                            dropdownColor: isDark
                                ? AppColors.darkSurface
                                : AppColors.lightSurface,
                            items: SupportedBank.values.map((bank) {
                              return DropdownMenuItem<SupportedBank>(
                                value: bank,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        bank.displayName,
                                        style: TextStyle(
                                          color: AppColors.textPrimary(context),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.accentCyan.withValues(
                                          alpha: 0.15,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        bank.statementFormat,
                                        style: TextStyle(
                                          color: AppColors.primaryText(context),
                                          fontSize: Theme.of(context)
                                              .textTheme
                                              .bodySmall!
                                              .fontSize,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                            onChanged: (SupportedBank? newBank) {
                              if (newBank != null) {
                                setDialogState(() {
                                  selectedBank = newBank;
                                  dialogError = null;
                                });
                                controller.clearBankStatementError();
                              }
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Derived Format Banner
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: AppColors.accentCyan.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.accentCyan.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.auto_awesome,
                              color: AppColors.accentCyan,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Bu banka için ekstre formatı otomatik olarak ${selectedBank.statementFormat} (${selectedBank.fileExtension}) olarak tanımlanacaktır.',
                                style: TextStyle(
                                  color: AppColors.primaryText(context),
                                  fontSize: Theme.of(context)
                                      .textTheme
                                      .bodySmall!
                                      .fontSize,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      // IBAN
                      TextFormField(
                        textInputAction: TextInputAction.next,
                        controller: ibanController,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        onChanged: (_) {
                          if (dialogError != null) {
                            setDialogState(() => dialogError = null);
                          }
                          if (controller.bankStatementError != null) {
                            controller.clearBankStatementError();
                          }
                        },
                        validator: (value) => validateBankIban(
                          value,
                          eftCode: selectedBank.eftCode,
                          bankName: selectedBank.displayName,
                        ),
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                        decoration: InputDecoration(
                          labelText: 'IBAN Numarası',
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          hintText: 'TR000000000000000000000000',
                          hintStyle: TextStyle(
                            color: AppColors.textSecondary(context)
                                .withValues(alpha: 0.5),
                          ),
                          filled: true,
                          fillColor: isDark
                              ? AppColors.lightTextPrimary
                              : const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(
                              color: AppColors.border(context),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Account Holder
                      TextFormField(
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => unawaited(saveBankAccount()),
                        controller: holderController,
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        onChanged: (_) {
                          if (dialogError != null) {
                            setDialogState(() => dialogError = null);
                          }
                          if (controller.bankStatementError != null) {
                            controller.clearBankStatementError();
                          }
                        },
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Hesap sahibi gerekli.'
                            : null,
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: 13,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Hesap Sahibi / Site Unvanı',
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          hintText: 'Örn. Site Yönetimi',
                          hintStyle: TextStyle(
                            color: AppColors.textSecondary(context)
                                .withValues(alpha: 0.5),
                          ),
                          filled: true,
                          fillColor: isDark
                              ? AppColors.lightTextPrimary
                              : const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(
                              color: AppColors.border(context),
                            ),
                          ),
                        ),
                      ),
                      if (dialogError != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: AppColors.accentRed.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(AppRadius.chip),
                            border: Border.all(
                              color: AppColors.accentRed.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: AppColors.accentRed,
                                size: 16,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  dialogError!,
                                  style: TextStyle(
                                    color: AppColors.dangerText(context),
                                    fontSize: Theme.of(context)
                                        .textTheme
                                        .bodySmall!
                                        .fontSize,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            TextButton(
                              onPressed: () {
                                if (dialogError != null &&
                                    controller.bankStatementError ==
                                        dialogError) {
                                  controller.clearBankStatementError();
                                }
                                Navigator.of(dialogCtx).pop();
                              },
                              child: Text(
                                AppStrings.cancel,
                                style: TextStyle(
                                  color: AppColors.textSecondary(context),
                                ),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: saveBankAccount,
                              icon: const Icon(Icons.check, size: 16),
                              label: const Text('Kaydet & Formatı Uygula'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryFill,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ],
                        ),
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
