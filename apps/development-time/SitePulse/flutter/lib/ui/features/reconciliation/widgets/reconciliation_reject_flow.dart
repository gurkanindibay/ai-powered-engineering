import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../components/sp_dialog_pages.dart';
import '../../../design_system/sp_feedback.dart';

/// Asks for a reason and rejects [item], so it can no longer be collected.
/// A rejected line is dropped from [selectedMatchIds] when the list it was
/// rejected from has a selection. Returns whether the server accepted it.
Future<bool> rejectStatementLine(
  BuildContext context,
  ReconciliationQueueItem item,
  Future<bool> Function(ReconciliationQueueItem item, String reason) reject, {
  Set<String>? selectedMatchIds,
}) async {
  final reason = await showSpTextPrompt(
    context: context,
    title: 'Hareketi Reddet',
    label: 'Ret gerekçesi',
    message: item.transaction.description,
    submitLabel: 'Reddet',
  );
  if (reason == null) return false;
  var ok = false;
  var failure = 'Banka hareketi reddedilemedi. Lütfen tekrar deneyin.';
  try {
    ok = await reject(item, reason);
  } on ApiException catch (error) {
    failure = error.statusCode == 409
        ? 'Bu hareket daha önce onaylanmış veya reddedilmiş; reddedilemez.'
        : 'Bu hareketi reddetme yetkiniz yok.';
  }
  if (ok) selectedMatchIds?.remove(item.matchId);
  if (!context.mounted) return ok;
  if (ok) {
    SpToast.success(context, 'Banka hareketi reddedildi.');
  } else {
    SpToast.error(context, failure);
  }
  return ok;
}
