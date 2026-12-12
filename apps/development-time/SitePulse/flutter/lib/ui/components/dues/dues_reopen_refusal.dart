import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';

import '../../design_system/sp_feedback.dart';

/// FB-3: shows the catalogue text of a refused reopen request. RC-7 offers the
/// allowed alternative (the month and its later months in one request), which
/// reuses the reason already entered so it is one tap away.
void showReopenRefusal(
  BuildContext context, {
  required PeriodRefusalCode? code,
  required Future<bool> Function() requestTogether,
  required Future<void> Function() onTogetherSucceeded,
  required VoidCallback onTogetherRefused,
}) {
  if (code == null) {
    SpToast.error(
      context,
      'Yeniden açma isteği gönderilemedi. Lütfen yeniden deneyin.',
    );
    return;
  }
  final refusal = PeriodRefusalCatalogue.forCode(code);
  SpToast.error(
    context,
    refusal.messageTr,
    action: code == PeriodRefusalCode.rc7
        ? SnackBarAction(
            label: refusal.alternativeLabelTr,
            onPressed: () async {
              final ok = await requestTogether();
              if (!context.mounted) return;
              if (!ok) {
                onTogetherRefused();
                return;
              }
              await onTogetherSucceeded();
              if (!context.mounted) return;
              SpToast.success(
                context,
                'Yeniden açma isteği Finans Masası > Talepler bölümüne eklendi.',
              );
            },
          )
        : null,
  );
}
