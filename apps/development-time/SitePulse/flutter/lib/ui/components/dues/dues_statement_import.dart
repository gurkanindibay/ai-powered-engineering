import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/bank_file_picker.dart';
import 'package:sitepulse/bank_statement_sample_generator.dart';
import 'package:sitepulse/platform_env.dart';

import '../../../testing/test_id.dart';
import '../../dashboard/dashboard_controller.dart';

import '../../design_system/sp_feedback.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../app_fullscreen_page.dart';
import '../../features/reconciliation/views/bank_statement_reconciliation_page.dart';
import 'import_summary_review_dialog.dart';
import '../sp_dialog_pages.dart';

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
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            spSnackBar(
              kind: ToastKind.error,
              content: testId(
                'snackbar_import_error',
                Text(
                  controller.bankStatementError ??
                      'Format uyuşmazlığı nedeniyle dosya reddedildi.',
                ),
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
  await controller.fetchBankCatalog();
  if (!context.mounted) return;
  final isDark = AppColors.isDark(context);
  showSpSheetPage<Object?>(
    context: context,
    backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
    builder: (ctx) {
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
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
              const SizedBox(height: 8),
              Text(
                'Kuveyt Türk (.xlsx), İş Bankası (.xls / .csv) veya MT940 formatlarını seçin:',
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 16),
              testId(
                'btn_import_pick_file',
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.accentCyan.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.file_upload_outlined,
                      color: AppColors.accentCyan,
                    ),
                  ),
                  title: const Text(
                    'Cihazdan Dosya Seç (.xlsx, .xls, .csv)',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text('Kuveyt Türk, İş Bankası, Garanti vb.'),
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

              ..._buildBankSampleDownloads(context, controller),
            ],
          ),
        ),
      );
    },
  );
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
