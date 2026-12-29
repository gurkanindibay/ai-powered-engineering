import 'dart:async';
import 'package:flutter/material.dart';

import 'package:sitepulse/bank_file_picker.dart';
import '../../../dashboard/dashboard_controller.dart';
import '../../../design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../../../components/dues/skipped_statement_lines.dart';

/// Loads a bank statement from a file or from pasted text.
class StatementUploadSection extends StatefulWidget {
  final DashboardController controller;
  final TextEditingController textController;
  final Set<String> selectedMatchIds;

  /// The page's `setState`: selection changes also redraw its bottom bar.
  final void Function(VoidCallback) update;
  final VoidCallback onSelectAllPending;

  const StatementUploadSection({
    super.key,
    required this.controller,
    required this.textController,
    required this.selectedMatchIds,
    required this.update,
    required this.onSelectAllPending,
  });

  @override
  State<StatementUploadSection> createState() => _StatementUploadSectionState();
}

class _StatementUploadSectionState extends State<StatementUploadSection> {
  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 2. Direct File Upload Action
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppColors.accentCyan.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.accentCyan.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.file_upload_outlined,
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
                      'Doğrudan Banka Dosyası Yükle',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      widget.controller.siteBankAccount != null
                          ? '${widget.controller.siteBankAccount!.bankName} (${widget.controller.siteBankAccount!.statementFormat} - ${widget.controller.siteBankAccount!.supportedBank?.fileExtension ?? ""})'
                          : 'Kuveyt Türk (.xlsx), İş Bankası (.xls), CSV veya MT940',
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
              ElevatedButton.icon(
                onPressed: () async {
                  if (widget.controller.siteBankAccount == null) {
                    await widget.controller.fetchBankAccount();
                  }
                  final activeAccount = widget.controller.siteBankAccount;
                  final acceptFilter =
                      activeAccount?.supportedBank?.fileExtension;
                  final picked = await pickBankFile(accept: acceptFilter);
                  if (picked != null) {
                    if (!widget.controller.isTestMode) {
                      await widget.controller.fetchReconciliationQueue();
                    }
                    final success = widget.controller.parseBankStatementFile(
                      fileName: picked.name,
                      bytes: picked.bytes,
                    );
                    if (!success) {
                      widget.update(() {
                        widget.selectedMatchIds.clear();
                      });
                      if (context.mounted) {
                        SpToast.error(
                          context,
                          widget.controller.bankStatementError ??
                              'Format uyuşmazlığı nedeniyle dosya reddedildi.',
                        );
                      }
                      return;
                    }
                    if (context.mounted) {
                      dismissStaleErrorToast(ScaffoldMessenger.of(context));
                    }
                    final persisted = await widget
                        .controller
                        .reconciliationController
                        .persistQueue(widget.controller.reconciliationQueue);
                    widget.update(() {
                      widget.textController.text =
                          '${picked.name} yüklendi (${widget.controller.reconciliationQueue.length} hareket ayrıştırıldı)';
                      widget.onSelectAllPending();
                    });
                    unawaited(widget.controller.fetchReconciliationQueue());
                    if (context.mounted) {
                      if (persisted) {
                        SpToast.success(
                          context,
                          '${picked.name} başarıyla yüklendi ve dairelerle eşleştirildi!',
                        );
                      } else {
                        SpToast.warning(
                          context,
                          'Ekstre satırları sunucuya kaydedilemedi; sayfa yenilenirse kaybolabilir.',
                        );
                      }
                    }
                  }
                },
                icon: const Icon(Icons.upload_file, size: 16),
                label: const Text('Dosya Yükle'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // 3. Text Area
        Container(
          decoration: BoxDecoration(
            color: isDark
                ? AppColors.lightTextPrimary
                : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border(context)),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: AppSpacing.sm,
          ),
          child: TextFormField(
            textInputAction: TextInputAction.newline,
            controller: widget.textController,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            validator: (value) => (value ?? '').trim().isEmpty
                ? 'Ekstre içeriği boş olamaz.'
                : null,
            maxLines: 4,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
              color: AppColors.textPrimary(context),
            ),
            decoration: const InputDecoration(
              labelText: 'Ekstre içeriği',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              border: InputBorder.none,
              hintText: 'Banka ekstresi satırlarını veya MT940 içeriğini buraya yapıştırın...',
            ),
          ),
        ),

        const SizedBox(height: 12),

        SkippedStatementLines(
          skipped: widget.controller.reconciliationController.skippedLines,
          lineCount:
              widget.controller.reconciliationController.statementLineCount,
          alreadyWaiting:
              widget.controller.reconciliationController.alreadyWaitingCount,
        ),

        // Action Button: Parse
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () async {
              final text = widget.textController.text.trim();
              if (text.isEmpty) return;
              if (!widget.controller.isTestMode) {
                await widget.controller.fetchReconciliationQueue();
              }
              final success = widget.controller.parseBankStatement(text);
              if (!success) {
                widget.update(() {
                  widget.selectedMatchIds.clear();
                });
                if (context.mounted &&
                    widget.controller.bankStatementError != null) {
                  SpToast.error(context, widget.controller.bankStatementError!);
                }
                return;
              }
              if (context.mounted) {
                dismissStaleErrorToast(ScaffoldMessenger.of(context));
              }
              final persisted = await widget
                  .controller
                  .reconciliationController
                  .persistQueue(widget.controller.reconciliationQueue);
              if (!persisted && context.mounted) {
                SpToast.warning(
                  context,
                  'Ekstre satırları sunucuya kaydedilemedi; sayfa yenilenirse kaybolabilir.',
                );
              }
              widget.update(() {
                widget.onSelectAllPending();
              });
              unawaited(widget.controller.fetchReconciliationQueue());
            },
            icon: const Icon(Icons.sync_alt, size: 16),
            label: const Text('Ekstre Ayrıştır & Daireleri Eşleştir'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.accentCyan,
              side: const BorderSide(color: AppColors.accentCyan),
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.control),
              ),
            ),
          ),
        ),

        const SizedBox(height: 20),
      ],
    );
  }
}
