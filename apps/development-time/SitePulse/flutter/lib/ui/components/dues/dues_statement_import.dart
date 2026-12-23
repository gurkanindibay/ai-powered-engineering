import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/bank_file_picker.dart';
import 'package:sitepulse/bank_statement_sample_generator.dart';
import 'package:sitepulse/platform_env.dart';

import '../../../testing/test_id.dart';
import '../../dashboard/dashboard_controller.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';

import '../../design_system/sp_feedback.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../app_fullscreen_page.dart';
import '../../features/reconciliation/views/bank_statement_reconciliation_page.dart';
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
    final persisted = await controller.reconciliationController.persistQueue(
      controller.reconciliationQueue,
    );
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
) {
  final queue = controller.reconciliationQueue;
  final matchedItems = queue
      .where((q) => q.isPendingApproval)
      .toList();
  final unmatchedItems = queue
      .where((q) => q.status == 'ESLESTIRILEMEDI')
      .toList();
  final alreadyUploadedItems = queue
      .where((q) => q.isAlreadyUploaded)
      .toList();
  final expenseItems = queue.where((q) => q.status == 'GIDER').toList();

  Decimal matchedSum = Decimal.zero;
  for (final m in matchedItems) {
    matchedSum += m.transaction.amount;
  }

  Decimal unmatchedSum = Decimal.zero;
  for (final u in unmatchedItems) {
    unmatchedSum += u.transaction.amount;
  }

  Decimal alreadyUploadedSum = Decimal.zero;
  for (final a in alreadyUploadedItems) {
    alreadyUploadedSum += a.transaction.amount;
  }

  final isDark = AppColors.isDark(context);

  showSpPage<Object?>(
    context: context,
    builder: (ctx) {
      return SpDialogPage(
        backgroundColor: isDark
            ? AppColors.darkSurface
            : AppColors.lightSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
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
                      Icons.analytics_outlined,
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
                          'İçe Aktarma Ara Sonucu',
                          style: TextStyle(
                            color: AppColors.textPrimary(context),
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          fileName,
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Breakdown Cards
              testId(
                'import_summary_matched',
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.accentGreen.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.accentGreen.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          runSpacing: 4,
                          children: [
                            const Icon(
                              Icons.check_circle,
                              color: AppColors.accentGreen,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Eşleşen Daireler (${matchedItems.length})',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppColors.successText(context),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: Text(
                          formatTry(matchedSum),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.successText(context),
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              testId(
                'import_summary_unmatched',
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.accentOrange.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.accentOrange.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          runSpacing: 4,
                          children: [
                            const Icon(
                              Icons.help_outline,
                              color: AppColors.accentOrange,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Eşleşemeyen (${unmatchedItems.length})',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppColors.warningText(context),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: Text(
                          formatTry(unmatchedSum),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.warningText(context),
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (alreadyUploadedItems.isNotEmpty) ...[
                const SizedBox(height: 8),
                testId(
                  'import_summary_already_uploaded',
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.accentCyan.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.accentCyan.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            runSpacing: 4,
                            children: [
                              const Icon(
                                Icons.history,
                                color: AppColors.accentCyan,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Mükerrer / Zaten Yüklendi (${alreadyUploadedItems.length})',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primaryText(context),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Flexible(
                          child: Text(
                            formatTry(alreadyUploadedSum),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: AppColors.primaryText(context),
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (expenseItems.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.grey.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          runSpacing: 4,
                          children: [
                            const Icon(
                              Icons.receipt_long,
                              color: Colors.blueGrey,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Gider / Masraf (${expenseItems.length})',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Colors.blueGrey,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: const Text(
                          'Aidattan Düşüldü',
                          style: TextStyle(
                            color: Colors.blueGrey,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              // Actions
              if (matchedItems.isNotEmpty)
                SizedBox(
                  width: double.infinity,
                  child: testId(
                    'btn_confirm_matched_import',
                    ElevatedButton.icon(
                      onPressed: () async {
                        final ids = matchedItems.map((m) => m.matchId).toList();
                        Navigator.pop(ctx);
                        final ok = await controller.confirmReconciliation(ids);
                        if (!context.mounted) return;
                        if (ok) {
                          SpToast.success(
                            context,
                            '${matchedItems.length} dairenin aidat tahsilatı onaylandı!',
                          );
                        } else {
                          SpToast.error(
                            context,
                            'Aidat tahsilatı onaylanamadı. Lütfen tekrar deneyin.',
                          );
                        }
                      },
                      icon: const Icon(Icons.done_all, size: 16),
                      label: Text(
                        'Eşleşenleri Onayla & Kaydet (${matchedItems.length})',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.successFill,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (unmatchedItems.isNotEmpty)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          onShowUnmatched();
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.accentOrange,
                          side: const BorderSide(color: AppColors.accentOrange),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text(
                          'Eşleşmeyenleri Gör',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  if (unmatchedItems.isNotEmpty) const SizedBox(width: 8),
                  Expanded(
                    child: TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        AppFullscreenPage.push<Object?>(
                          context: context,
                          builder: (_) => BankStatementReconciliationPage(
                            controller: controller,
                          ),
                        );
                      },
                      child: Text(
                        'Tam Ekran Detay',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.primaryText(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
