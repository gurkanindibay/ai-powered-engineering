import 'package:flutter/material.dart';
import 'package:sitepulse/platform_env.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

/// Downloads the closing pack of one month; the latest closing record when no
/// [version] is given.
Future<void> downloadClosingPack(
  BuildContext context, {
  required PaymentsPhase3Repository repository,
  required String periodId,
  required String periodName,
  int? version,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final resolved =
        version ??
        (await repository.billingPeriodSnapshots(periodId)).last.version;
    final filename = 'kapanis-paketi-$periodName-v$resolved.pdf';
    final bytes = await repository.closingPackPdf(periodId, resolved);
    final saved = downloadBytes(filename, bytes, 'application/pdf');
    SpToast.showOn(
      messenger,
      saved
          ? '$filename indirildi.'
          : 'PDF indirme bu platformda desteklenmiyor.',
      saved ? ToastKind.success : ToastKind.warning,
    );
  } catch (error, stackTrace) {
    AppLogger.warn(
      'Closing pack download failed',
      tag: 'DuesPeriods',
      error: error,
      stackTrace: stackTrace,
    );
    SpToast.showOn(
      messenger,
      'Kapanış paketi indirilemedi. Tekrar deneyin.',
      ToastKind.error,
    );
  }
}
