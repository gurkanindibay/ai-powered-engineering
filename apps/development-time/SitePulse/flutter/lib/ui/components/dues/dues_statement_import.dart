import 'dart:async';

import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/bank_file_picker.dart';
import 'package:sitepulse/bank_statement_sample_generator.dart';
import 'package:sitepulse/platform_env.dart';

import '../../../testing/test_id.dart';
import '../../dashboard/dashboard_controller.dart';

import '../../design_system/sp_feedback.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../app_fullscreen_page.dart';
import '../../features/reconciliation/views/bank_statement_reconciliation_page.dart';
import '../../features/reconciliation/widgets/reconciliation_account_section.dart';
import 'import_summary_review_dialog.dart';
import '../sp_dialog_pages.dart';

String _acceptedExtension(SiteBankAccount account) {
  final ext = account.supportedBank?.fileExtension;
  if (ext != null && ext.isNotEmpty) return ext;
  return switch (account.statementFormat.toUpperCase()) {
    'CSV' => '.csv',
    'MT940' => '.sta',
    _ => '.xlsx',
  };
}

/// Uploading a bank statement from the dues screen, from file choice to the
/// import summary.

Future<void> handleStatementFileUpload(
  BuildContext context,
  DashboardController controller,
  VoidCallback onShowUnmatched,
) async {
  if (controller.siteBankAccount == null) {
    await controller.fetchBankAccount();
  }
  final activeAccount = controller.siteBankAccount;
  final acceptFilter = activeAccount?.supportedBank?.fileExtension;
  final picked = await pickBankFile(accept: acceptFilter);
  if (picked != null) {
    // Lines already waiting on the server must be known before parsing.
    if (!controller.isTestMode) await controller.fetchReconciliationQueue();
    final success = controller.parseBankStatementFile(
      fileName: picked.name,
      bytes: picked.bytes,
    );
    if (!success) {
      if (context.mounted) {
        final errorMessage = controller.bankStatementError ??
            'Format uyuşmazlığı nedeniyle dosya reddedildi.';
        controller.clearBankStatementError();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            spSnackBar(
              kind: ToastKind.error,
              content: testId(
                'snackbar_import_error',
                Text(errorMessage),
              ),
            ),
          );
      }
      return;
    }
    final (:persisted, :imported) = await controller.stageImportedQueue();
    if (!persisted && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          spSnackBar(
            kind: ToastKind.warning,
            content: const Text(
              'Ekstre satırları sunucuya kaydedilemedi; sayfa yenilenirse kaybolabilir.',
            ),
          ),
        );
    }
    if (context.mounted) {
      _showImportSummaryModal(
        context,
        controller,
        onShowUnmatched,
        picked.name,
        imported,
      );
    }
  }
}

Future<void> showStatementImportOptions(
  BuildContext context,
  DashboardController controller,
  VoidCallback onShowUnmatched,
) async {
  await Future.wait([
    controller.fetchBankCatalog(),
    controller.fetchBankAccount(),
  ]);
  if (!context.mounted) return;
  final isDark = AppColors.isDark(context);
  final activeAccount = controller.siteBankAccount;
  final acceptedExt =
      activeAccount == null ? null : _acceptedExtension(activeAccount);
  unawaited(showSpSheetPage<Object?>(
    context: context,
    backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
    builder: (ctx) {
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'Banka Ekstresi / Excel İçe Aktar',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: (activeAccount == null ? SpTone.warning : SpTone.info)
                      .tint(context),
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  border: Border.all(
                    color:
                        (activeAccount == null ? SpTone.warning : SpTone.info)
                            .accent(context)
                            .withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.account_balance_outlined,
                      size: 18,
                      color:
                          (activeAccount == null ? SpTone.warning : SpTone.info)
                              .accent(context),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        activeAccount != null
                            ? '${activeAccount.bankName} · ${activeAccount.statementFormat} ($acceptedExt)'
                            : 'Aktif banka hesabı tanımlı değil',
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    testId(
                      'btn_import_change_bank',
                      TextButton.icon(
                        key: const Key('btn_import_change_bank'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          showChangeBankAccountDialog(context, controller);
                        },
                        icon: const Icon(SpIcons.edit, size: 14),
                        label: Text(
                          activeAccount != null ? 'Değiştir' : 'Tanımla',
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: SpTone.info.foreground(context),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                activeAccount != null
                    ? 'Aktif banka hesabınız (${activeAccount.bankName}) yalnızca ${activeAccount.statementFormat} ($acceptedExt) formatındaki ekstreleri kabul eder.'
                    : 'Önce banka hesabınızı tanımlayın veya desteklenen bir ekstre dosyası (.xlsx, .xls, .csv, .sta) seçin.',
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              testId(
                'btn_import_pick_file',
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: SpTone.info.tint(context),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.file_upload_outlined,
                      color: SpTone.info.accent(context),
                    ),
                  ),
                  title: Text(
                    acceptedExt != null
                        ? 'Cihazdan Dosya Seç ($acceptedExt)'
                        : 'Cihazdan Dosya Seç (.xlsx, .xls, .csv, .sta)',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    activeAccount != null
                        ? '${activeAccount.bankName} · ${activeAccount.statementFormat}'
                        : 'Banka hesabı tanımlanmadığında format kısıtlaması uygulanmaz.',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    handleStatementFileUpload(
                      context,
                      controller,
                      onShowUnmatched,
                    );
                  },
                ),
              ),
              testId(
                'btn_import_paste_statement',
                ListTile(
                  key: const Key('btn_import_paste_statement'),
                  leading: Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: SpTone.accent.tint(context),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.content_paste_outlined,
                      color: SpTone.accent.accent(context),
                    ),
                  ),
                  title: const Text(
                    'Ekstre Metni Yapıştır / Detaylı Eşleştir',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Banka hareketlerini veya MT940 metnini yapıştırarak eşleştirin.',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    BankStatementReconciliationPage.open(
                      context,
                      controller: controller,
                    );
                  },
                ),
              ),

              ..._buildBankSampleDownloads(context, controller),
            ],
          ),
        ),
      );
    },
  ));
}

List<Widget> _buildBankSampleDownloads(
  BuildContext context,
  DashboardController controller,
) {
  final excelBanks =
      controller.bankCatalog.where((bank) => bank.supportsExcel).toList()
        ..sort((a, b) => a.displayName.compareTo(b.displayName));
  if (excelBanks.isEmpty) return const [];

  return [
    const Divider(height: 24),
    Text(
      'Örnek Excel ekstreleri',
      style: TextStyle(
        color: AppColors.textPrimary(context),
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    ),
    const SizedBox(height: 4),
    Text(
      'İşleyişi denemek için kurgusal işlem içeren bir örnek indirin.',
      style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
    ),
    const SizedBox(height: 8),
    for (final bank in excelBanks)
      testId(
        'btn_download_bank_sample_${bank.code.toLowerCase()}',
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.download_outlined),
          title: Text('${bank.displayName} örnek ekstresi'),
          subtitle: const Text('Excel çalışma kitabı (.xlsx)'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _downloadBankSample(context, controller, bank),
        ),
      ),
  ];
}

void _downloadBankSample(
  BuildContext context,
  DashboardController controller,
  BankCatalogEntry bank,
) {
  final saved = downloadBytes(
    BankStatementSampleGenerator.fileName(bank),
    BankStatementSampleGenerator.create(bank),
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  );
  ScaffoldMessenger.of(context).showSnackBar(
    spSnackBar(
      kind: saved ? ToastKind.success : ToastKind.warning,
      content: Text(
        saved
            ? 'Örnek ekstre indirildi.'
            : 'Bu cihazda dosya indirme desteklenmiyor.',
      ),
    ),
  );
}

void _showImportSummaryModal(
  BuildContext context,
  DashboardController controller,
  VoidCallback onShowUnmatched,
  String fileName,
  List<ReconciliationQueueItem> imported,
) {
  showSpPage<Object?>(
    context: context,
    builder: (_) => ImportSummaryReviewDialog(
      queue: imported,
      fileName: fileName,
      skippedLines: controller.reconciliationController.skippedLines,
      statementLineCount: controller.reconciliationController.statementLineCount,
      alreadyWaitingCount:
          controller.reconciliationController.alreadyWaitingCount,
      onConfirm: (ids, debtors) => controller.confirmReconciliation(
        ids,
        debtorAssignments: debtors,
      ),
      loadPayerRoles: controller.reconciliationController.payerRoles,
      loadBatchPayerRoles: controller.reconciliationController.payerRoles,
      successMessage: () => controller.reconciliationSuccessMessage,
      failureReason: () => controller.reconciliationController.confirmationError,
      loadDebtQuote: controller.reconciliationController.debtQuote,
      onShowUnmatched: onShowUnmatched,
      onOpenDetail: () => AppFullscreenPage.push<Object?>(
        context: context,
        builder: (_) => BankStatementReconciliationPage(controller: controller),
      ),
    ),
  );
}
