import 'package:flutter/widgets.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

import '../../design_system/sp_feedback.dart';

/// Approving a reopen changes a closed month, so it is confirmed first (UX-11).
Future<bool> confirmReopenApproval(
  BuildContext context,
  PeriodReopenRequest request,
) {
  final month = request.periodName ?? request.periodId;
  final later = request.additionalPeriodIds.length;
  return showSpConfirmDialog(
    context,
    title: '$month yeniden açılsın mı?',
    message:
        '$month ayı${later == 0 ? '' : ' ve sonraki $later ay'} yeniden açılır '
        've "Düzeltiliyor" olur. Ay yeniden kapatılana kadar sonraki aylar '
        'kapatılamaz.',
    confirmLabel: 'Yeniden aç',
    confirmKey: 'reopen_confirm_${request.id}',
  );
}
