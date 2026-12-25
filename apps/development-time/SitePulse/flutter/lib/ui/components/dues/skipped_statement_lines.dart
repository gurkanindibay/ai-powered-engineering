import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/skipped_bank_line.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../testing/test_id.dart';

/// How many statement lines were read, and each line that was left out with its
/// line number and reason. Empty when nothing was skipped or already waiting.
class SkippedStatementLines extends StatelessWidget {
  final List<SkippedBankLine> skipped;
  final int lineCount;

  /// Lines already in the waiting list from an earlier upload.
  final int alreadyWaiting;

  const SkippedStatementLines({
    super.key,
    required this.skipped,
    required this.lineCount,
    this.alreadyWaiting = 0,
  });

  @override
  Widget build(BuildContext context) {
    if (skipped.isEmpty && alreadyWaiting == 0) return const SizedBox.shrink();
    final style = TextStyle(
      fontSize: 12,
      color: AppColors.textSecondary(context),
    );
    return testId(
      'import_skipped_lines',
      Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (skipped.isNotEmpty)
              Text(
                '${lineCount - skipped.length} satır okundu, ${skipped.length} satır atlandı',
                style: style.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary(context),
                ),
              ),
            for (final line in skipped)
              Text(
                'Satır ${line.lineNumber}: ${line.reason} • ${line.content}',
                style: style,
              ),
            if (alreadyWaiting > 0)
              Text(
                '$alreadyWaiting satır daha önce yüklenmiş ve bekleme listesinde; yeni kayıt açılmadı.',
                style: style,
              ),
          ],
        ),
      ),
    );
  }
}
