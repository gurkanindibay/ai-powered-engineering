import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../../l10n/app_strings.dart';
import '../../../components/manual_unit_assignment_page.dart';
import '../../../components/sp_dialog_pages.dart';
import '../../../dashboard/dashboard_controller.dart';
import '../../../design_system/sp_feedback.dart';
import 'reconciliation_debt_view.dart';

/// Confirming matches into the ledger: one at a time, in a batch, or after
/// assigning the unit by hand. [update] is the owning page's `setState`.

Future<void> openManualAssignment(
  BuildContext context,
  DashboardController controller,
  Set<String> selectedMatchIds,
  void Function(VoidCallback) update,
  ReconciliationQueueItem item,
) async {
  final result = await Navigator.push<dynamic>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (ctx) =>
          ManualUnitAssignmentPage(
            item: item,
            flats: controller.flatsList,
            loadDebtQuote: controller.reconciliationController.debtQuote,
          ),
    ),
  );

  if (result != null) {
    final FlatPaymentStatus selectedFlat = (result is ManualAssignmentResult)
        ? result.flat
        : (result as FlatPaymentStatus);
    final bool sendMsg = (result is ManualAssignmentResult)
        ? result.sendOptionalMessage
        : false;
    final String? msgText = (result is ManualAssignmentResult)
        ? result.optionalMessageText
        : null;
    final bool rememberIban = (result is ManualAssignmentResult)
        ? result.rememberSenderIban
        : true;

    final ok = await controller.assignAndConfirmTransaction(
      item: item,
      block: selectedFlat.block,
      unitNo: selectedFlat.unitNo,
      optionalHostMessage: sendMsg ? msgText : null,
      rememberSenderIban: rememberIban,
    );

    if (!context.mounted) return;
    update(() {
      if (ok) selectedMatchIds.remove(item.matchId);
    });
    if (!ok) {
      showReconciliationRefusal(context, controller);
      return;
    }

    final flatDesc = unitLabel(selectedFlat.block, selectedFlat.unitNo);
    final detail = controller.reconciliationSuccessMessage;
    SpToast.success(
      context,
      detail != null
          ? '${item.transaction.senderName ?? "İşlem"} -> $flatDesc (${selectedFlat.residentLabel}) ile eşleştirildi. $detail'
          : '${item.transaction.senderName ?? "İşlem"} -> $flatDesc (${selectedFlat.residentLabel}) ile eşleştirildi ve onaylandı!',
    );
  }
}

/// Says why an approval did not go through.
void showReconciliationRefusal(
  BuildContext context,
  DashboardController controller,
) {
  SpToast.error(
    context,
    controller.reconciliationController.confirmationError ?? 'Banka işlemi onaylanamadı.',
  );
}

Future<void> showSingleItemConfirmationDialog(
  BuildContext context,
  DashboardController controller,
  Set<String> selectedMatchIds,
  void Function(VoidCallback) update,
  ReconciliationQueueItem item,
) async {
  final residentName = item.matchedResidentName ?? 'Kat Sakini';
  final unitDesc = item.matchedUnitDesc;
  final txn = item.transaction;

  bool sendMessage = false;
  bool settlesOwnerCapitalDues = false;
  final quote = controller.reconciliationController.debtQuote(txn.date)
    ..ignore();
  final messageController = TextEditingController(
    text:
        'Sayın $residentName, $unitDesc nolu bağımsız bölümünüze ait ${formatTry(txn.amount)} tutarındaki aidat ödemeniz onaylanmış ve kayıtlara işlenmiştir. Teşekkür ederiz.',
  );

  final confirmed = await showSpPage<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final isDark = AppColors.isDark(dialogCtx);
          return SpDialogPage(
            backgroundColor: isDark
                ? AppColors.darkSurface
                : AppColors.lightSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.accentGreen.withValues(
                              alpha: 0.15,
                            ),
                            borderRadius: BorderRadius.circular(
                              AppRadius.control,
                            ),
                          ),
                          child: const Icon(
                            Icons.verified_user_outlined,
                            color: AppColors.accentGreen,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ödeme Eşleştirme Onayı',
                                style: TextStyle(
                                  color: AppColors.textPrimary(dialogCtx),
                                  fontSize: Theme.of(context)
                                      .textTheme
                                      .bodyLarge!
                                      .fontSize,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$unitDesc ($residentName) için ödeme onayı',
                                style: TextStyle(
                                  color: AppColors.textSecondary(dialogCtx),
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
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: settlesOwnerCapitalDues,
                      title: const Text('Malik adına demirbaş borcuna işle'),
                      subtitle: const Text(
                        'Açıklama tek başına bu işlemi seçmez.',
                      ),
                      onChanged: (value) => setDialogState(
                        () => settlesOwnerCapitalDues = value ?? false,
                      ),
                    ),

                    // Host / Payment Card
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surface(dialogCtx),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border(dialogCtx)),
                      ),
                      child: Column(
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
                                      Icons.apartment,
                                      color: AppColors.accentCyan,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      unitDesc,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      ' • $residentName',
                                      style: TextStyle(
                                        color: AppColors.textSecondary(
                                          dialogCtx,
                                        ),
                                        fontSize: Theme.of(context)
                                            .textTheme
                                            .bodySmall!
                                            .fontSize,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  formatTry(txn.amount),
                                  style: TextStyle(
                                    color: AppColors.successText(context),
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (item.matchedUnitId case final unitId?)
                            MatchedDebtPanel(
                              quote: quote,
                              unitId: unitId,
                              paying: txn.amount,
                            ),
                          const SizedBox(height: 6),
                          Text(
                            txn.description,
                            style: TextStyle(
                              color: AppColors.textSecondary(dialogCtx),
                              fontSize: Theme.of(context)
                                  .textTheme
                                  .bodySmall!
                                  .fontSize,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Optional Message Request Section
                    Material(
                      type: MaterialType.transparency,
                      child: CheckboxListTile(
                        value: sendMessage,
                        activeColor: AppColors.accentCyan,
                        onChanged: (val) {
                          setDialogState(() {
                            sendMessage = val ?? false;
                          });
                        },
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          'Sakine Bilgilendirme Mesajı Gönder (Opsiyonel)',
                          style: TextStyle(
                            color: AppColors.textPrimary(dialogCtx),
                            fontSize: Theme.of(context)
                                .textTheme
                                .bodySmall!
                                .fontSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    if (sendMessage) ...[
                      const SizedBox(height: 6),
                      TextFormField(
                        textInputAction: TextInputAction.newline,
                        controller: messageController,
                        maxLines: 3,
                        style: TextStyle(
                          color: AppColors.textPrimary(dialogCtx),
                          fontSize: Theme.of(context)
                              .textTheme
                              .bodySmall!
                              .fontSize,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Mesaj metni',
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          hintText: 'Sakine iletilecek mesaj metnini düzenleyebilirsiniz...',
                          filled: true,
                          fillColor: isDark
                              ? AppColors.lightTextPrimary
                              : const Color(0xFFF8FAFC),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              AppRadius.control,
                            ),
                            borderSide: BorderSide(
                              color: AppColors.border(dialogCtx),
                            ),
                          ),
                          contentPadding: const EdgeInsets.all(AppSpacing.md),
                        ),
                      ),
                    ],

                    const SizedBox(height: 22),

                    // Actions
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(dialogCtx, false),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.md,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.control,
                                ),
                              ),
                            ),
                            child: const Text(AppStrings.cancel),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => Navigator.pop(dialogCtx, true),
                            icon: const Icon(Icons.check, size: 16),
                            label: const Text('Eşleştirmeyi Onayla'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.successFill,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.md,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.control,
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

  if (confirmed == true && context.mounted) {
    final ok = await controller.confirmReconciliation(
      [item.matchId],
      optionalHostMessage: sendMessage ? messageController.text.trim() : null,
      settlesOwnerCapitalDues: settlesOwnerCapitalDues,
    );
    if (!context.mounted) return;
    if (!ok) {
      showReconciliationRefusal(context, controller);
      return;
    }
    update(() {
      selectedMatchIds.remove(item.matchId);
    });
    SpToast.success(
      context,
      controller.reconciliationSuccessMessage ??
          'Banka işlemi başarıyla onaylandı!',
    );
  }
}

Future<void> showBatchConfirmationDialog(
  BuildContext context,
  DashboardController controller,
  Set<String> selectedMatchIds,
  void Function(VoidCallback) update,
) async {
  final selectedItems = controller.reconciliationQueue
      .where((q) => selectedMatchIds.contains(q.matchId))
      .toList();
  if (selectedItems.isEmpty) return;

  final totalAmount = selectedItems.fold<Decimal>(
    Decimal.zero,
    (sum, item) => sum + item.transaction.amount,
  );

  bool sendMessage = false;
  bool settlesOwnerCapitalDues = false;
  final messageController = TextEditingController(
    text: 'Sayın Kat Sakini, aidat ödemeniz banka ekstresi ile eşleştirilmiş ve tahsilatınız muhasebeleştirilmiştir. Teşekkür ederiz.',
  );

  final confirmed = await showSpPage<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final isDark = AppColors.isDark(dialogCtx);
          return SpDialogPage(
            backgroundColor: isDark
                ? AppColors.darkSurface
                : AppColors.lightSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.accentGreen.withValues(
                              alpha: 0.15,
                            ),
                            borderRadius: BorderRadius.circular(
                              AppRadius.control,
                            ),
                          ),
                          child: const Icon(
                            Icons.check_circle_outline,
                            color: AppColors.accentGreen,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Eşleştirme ve Tahsilat Onayı',
                                style: TextStyle(
                                  color: AppColors.textPrimary(dialogCtx),
                                  fontSize: Theme.of(context)
                                      .textTheme
                                      .bodyLarge!
                                      .fontSize,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${selectedItems.length} daire için ödeme onayı ve opsiyonel bildirim',
                                style: TextStyle(
                                  color: AppColors.textSecondary(dialogCtx),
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
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: settlesOwnerCapitalDues,
                      title: const Text(
                        'Seçili ödemeleri malik demirbaş borcuna işle',
                      ),
                      subtitle: const Text(
                        'Açıklama tek başına bu işlemi seçmez.',
                      ),
                      onChanged: (value) => setDialogState(
                        () => settlesOwnerCapitalDues = value ?? false,
                      ),
                    ),

                    // Selected Items Summary
                    Container(
                      constraints: const BoxConstraints(maxHeight: 180),
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: AppColors.surface(dialogCtx),
                        borderRadius: BorderRadius.circular(AppRadius.control),
                        border: Border.all(color: AppColors.border(dialogCtx)),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: selectedItems.length,
                        separatorBuilder: (_, __) => Divider(
                          color: AppColors.border(dialogCtx),
                          height: 12,
                        ),
                        itemBuilder: (context, i) {
                          final item = selectedItems[i];
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  runSpacing: 4,
                                  children: [
                                    const Icon(
                                      Icons.apartment,
                                      size: 14,
                                      color: AppColors.accentCyan,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      item.matchedUnitDesc,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: Theme.of(context)
                                            .textTheme
                                            .bodySmall!
                                            .fontSize,
                                      ),
                                    ),
                                    if (item.matchedResidentName != null) ...[
                                      Text(
                                        ' • ${item.matchedResidentName}',
                                        style: TextStyle(
                                          color: AppColors.textSecondary(
                                            dialogCtx,
                                          ),
                                          fontSize: Theme.of(context)
                                              .textTheme
                                              .bodySmall!
                                              .fontSize,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  formatTry(item.transaction.amount),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: Theme.of(context)
                                        .textTheme
                                        .bodySmall!
                                        .fontSize,
                                    color: AppColors.successText(context),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Total Row
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            'Toplam Onaylanacak:',
                            style: TextStyle(
                              color: AppColors.textSecondary(dialogCtx),
                              fontSize: Theme.of(context)
                                  .textTheme
                                  .bodySmall!
                                  .fontSize,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Flexible(
                          child: Text(
                            formatTry(totalAmount),
                            style: TextStyle(
                              color: AppColors.successText(context),
                              fontSize: Theme.of(context)
                                  .textTheme
                                  .bodyLarge!
                                  .fontSize,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 18),

                    // Optional Message Request Section
                    Material(
                      type: MaterialType.transparency,
                      child: CheckboxListTile(
                        value: sendMessage,
                        activeColor: AppColors.accentCyan,
                        onChanged: (val) {
                          setDialogState(() {
                            sendMessage = val ?? false;
                          });
                        },
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          'Sakinlere Bilgilendirme Mesajı Gönder (Opsiyonel)',
                          style: TextStyle(
                            color: AppColors.textPrimary(dialogCtx),
                            fontSize: Theme.of(context)
                                .textTheme
                                .bodySmall!
                                .fontSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    if (sendMessage) ...[
                      const SizedBox(height: 6),
                      TextFormField(
                        textInputAction: TextInputAction.newline,
                        controller: messageController,
                        maxLines: 3,
                        style: TextStyle(
                          color: AppColors.textPrimary(dialogCtx),
                          fontSize: Theme.of(context)
                              .textTheme
                              .bodySmall!
                              .fontSize,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Mesaj metni',
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          hintText: 'Ev sahiplerine iletilecek mesaj metnini düzenleyebilirsiniz...',
                          filled: true,
                          fillColor: isDark
                              ? AppColors.lightTextPrimary
                              : const Color(0xFFF8FAFC),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              AppRadius.control,
                            ),
                            borderSide: BorderSide(
                              color: AppColors.border(dialogCtx),
                            ),
                          ),
                          contentPadding: const EdgeInsets.all(AppSpacing.md),
                        ),
                      ),
                    ],

                    const SizedBox(height: 22),

                    // Actions
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(dialogCtx, false),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.md,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.control,
                                ),
                              ),
                            ),
                            child: const Text(AppStrings.cancel),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => Navigator.pop(dialogCtx, true),
                            icon: const Icon(Icons.check, size: 16),
                            label: const Text('Onayla ve Kaydet'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.successFill,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.md,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.control,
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

  if (confirmed == true && context.mounted) {
    final ok = await controller.confirmReconciliation(
      selectedMatchIds.toList(),
      optionalHostMessage: sendMessage ? messageController.text.trim() : null,
      settlesOwnerCapitalDues: settlesOwnerCapitalDues,
    );
    if (!context.mounted) return;
    if (!ok) {
      showReconciliationRefusal(context, controller);
      return;
    }
    update(() {
      selectedMatchIds.clear();
    });
    SpToast.success(
      context,
      controller.reconciliationSuccessMessage ??
          'Banka işlemleri başarıyla onaylandı!',
    );
  }
}
