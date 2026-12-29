import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../components/manual_unit_assignment_page.dart';
import '../../../dashboard/dashboard_controller.dart';
import '../../../design_system/sp_feedback.dart';
import 'reconciliation_confirmation_dialog.dart';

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
      builder: (ctx) => ManualUnitAssignmentPage(
        item: item,
        flats: controller.flatsList,
        loadDebtQuote: controller.reconciliationController.debtQuote,
        loadPayerRoles: controller.reconciliationController.payerRoles,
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
    final String? debtorAssignment = (result is ManualAssignmentResult)
        ? result.debtorAssignment
        : null;

    final ok = await controller.assignAndConfirmTransaction(
      item: item,
      block: selectedFlat.block,
      unitNo: selectedFlat.unitNo,
      optionalHostMessage: sendMsg ? msgText : null,
      rememberSenderIban: rememberIban,
      debtorAssignments: {item.matchId: ?debtorAssignment},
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
    controller.reconciliationController.confirmationError ??
        'Banka işlemi onaylanamadı.',
  );
}

Future<void> showSingleItemConfirmationDialog(
  BuildContext context,
  DashboardController controller,
  Set<String> selectedMatchIds,
  void Function(VoidCallback) update,
  ReconciliationQueueItem item, {
  Future<ReconciliationDebtQuote?>? quote,
  Future<Map<String, ReconciliationPayer>>? payerRoles,
  String? initialDebtorAssignment,
  ValueChanged<String?>? onDebtorAssignmentChanged,
}) async {
  final txn = item.transaction;
  final debtQuote =
      quote ??
      (controller.reconciliationController.debtQuote(txn.date)..ignore());
  final rolesFuture =
      payerRoles ??
      (item.matchedUnitId != null
          ? (controller.reconciliationController
                  .payerRoles([item])
                  .catchError((_, _) => const <String, ReconciliationPayer>{})
              ..ignore())
          : Future.value(const <String, ReconciliationPayer>{}));

  final result = await showReconciliationConfirmationPage(
    context: context,
    items: [item],
    quoteFor: (_) => debtQuote,
    payerRoles: rolesFuture,
    initialDebtorAssignments: {item.matchId: ?initialDebtorAssignment},
    onDebtorAssignmentChanged: onDebtorAssignmentChanged == null
        ? null
        : (_, role) => onDebtorAssignmentChanged(role),
  );

  if (result == null || !context.mounted) return;
  final ok = await controller.confirmReconciliation(
    [item.matchId],
    optionalHostMessage: result.optionalMessage,
    settlesOwnerCapitalDues: result.settlesOwnerCapitalDues,
    debtorAssignments: result.debtorAssignments,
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

Future<void> showBatchConfirmationDialog(
  BuildContext context,
  DashboardController controller,
  Set<String> selectedMatchIds,
  void Function(VoidCallback) update, {
  Future<ReconciliationDebtQuote?> Function(DateTime)? quoteFor,
  Future<Map<String, ReconciliationPayer>>? payerRoles,
  Map<String, String>? initialDebtorAssignments,
  void Function(String matchId, String? role)? onDebtorAssignmentChanged,
}) async {
  final selectedItems = controller.reconciliationQueue
      .where((q) => selectedMatchIds.contains(q.matchId))
      .toList();
  if (selectedItems.isEmpty) return;

  final localQuotes = <DateTime, Future<ReconciliationDebtQuote?>>{};
  Future<ReconciliationDebtQuote?> resolveQuote(DateTime date) =>
      quoteFor != null
      ? quoteFor(date)
      : localQuotes.putIfAbsent(
          date,
          () => controller.reconciliationController.debtQuote(date)..ignore(),
        );

  final pendingWithUnit = selectedItems
      .where((q) => (q.assignedUnitId ?? q.matchedUnitId) != null)
      .toList(growable: false);
  final assignments = initialDebtorAssignments ?? const <String, String>{};
  final rolesFuture =
      payerRoles ??
      (pendingWithUnit.isEmpty
          ? Future.value(const <String, ReconciliationPayer>{})
          : (controller.reconciliationController
                  .payerRoles(
                    pendingWithUnit,
                    debtorAssignments: assignments,
                  )
                  .catchError((_, _) => const <String, ReconciliationPayer>{})
              ..ignore()));

  final result = await showReconciliationConfirmationPage(
    context: context,
    items: selectedItems,
    quoteFor: resolveQuote,
    payerRoles: rolesFuture,
    reloadPayerRoles: (items, movedTo, settlesOwnerCapitalDues) =>
        controller.reconciliationController.payerRoles(
          items,
          debtorAssignments: movedTo,
          settlesOwnerCapitalDues: settlesOwnerCapitalDues,
        ),
    initialDebtorAssignments: assignments,
    onDebtorAssignmentChanged: onDebtorAssignmentChanged,
    isBatch: true,
  );

  if (result == null || !context.mounted) return;
  final ok = await controller.confirmReconciliation(
    selectedItems.map((item) => item.matchId).toList(),
    optionalHostMessage: result.optionalMessage,
    settlesOwnerCapitalDues: result.settlesOwnerCapitalDues,
    debtorAssignments: result.debtorAssignments,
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
