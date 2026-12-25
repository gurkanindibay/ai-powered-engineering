import 'dart:math';

import 'package:flutter/material.dart';
import 'package:sitepulse/platform_env.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../tr_formats.dart';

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
  // One file name per pack: the list and the month screen both name the version.
  version ??= await _latestVersion(repository, periodId);
  final suffix = version == null ? '' : '-v$version';
  final filename = 'kapanis-paketi-${sortablePeriodKey(periodName)}$suffix.pdf';
  try {
    final bytes = await repository.closingPackPdf(periodId, version);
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

Future<int?> _latestVersion(
  PaymentsPhase3Repository repository,
  String periodId,
) async {
  try {
    final snapshots = await repository.billingPeriodSnapshots(periodId);
    return snapshots.isEmpty
        ? null
        : snapshots.map((s) => s.version).reduce(max);
  } catch (error, stackTrace) {
    AppLogger.warn(
      'Closing record lookup failed',
      tag: 'DuesPeriods',
      error: error,
      stackTrace: stackTrace,
    );
    return null;
  }
}
