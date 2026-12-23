import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../components/sp_dialog_pages.dart';
import '../../../design_system/sp_feedback.dart';

/// Asks for a reason and rejects [item], so it can no longer be collected.
/// Returns whether the server accepted the rejection.
Future<bool> rejectStatementLine(
  BuildContext context,
  ReconciliationQueueItem item,
  Future<bool> Function(ReconciliationQueueItem item, String reason) reject,
) async {
  final reason = await showSpTextPrompt(
    context: context,
    title: 'Hareketi Reddet',
    label: 'Ret gerekçesi',
    message: item.transaction.description,
    submitLabel: 'Reddet',
  );
  if (reason == null) return false;
  final ok = await reject(item, reason);
  if (!context.mounted) return ok;
  if (ok) {
    SpToast.success(context, 'Banka hareketi reddedildi.');
  } else {
    SpToast.error(context, 'Banka hareketi reddedilemedi. Lütfen tekrar deneyin.');
  }
  return ok;
}
