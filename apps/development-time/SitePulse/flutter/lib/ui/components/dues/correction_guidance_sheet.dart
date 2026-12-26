import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse_domain/domain/models/correction_guidance.dart';

import '../../../testing/test_id.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

/// Displays only the correction paths allowed for a closed-month debt
/// according to rules CR-1..CR-7 and EC-6.
class CorrectionGuidanceSheet extends StatelessWidget {
  const CorrectionGuidanceSheet({
    super.key,
    required this.periodName,
    required this.debtContext,
    this.onSelectPath,
    this.accountant = false,
  });

  final String periodName;
  final ClosedDebtContext debtContext;
  final ValueChanged<CorrectionPath>? onSelectPath;
  final bool accountant;

  @override
  Widget build(BuildContext context) {
    final paths = allowedCorrectionPaths(debtContext);
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$periodName · Düzeltme yolları',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            if (onSelectPath == null)
              const Text(AppStrings.correctionGuidanceReadOnly),
            if (debtContext.fiscalYearLocked)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Mali yıl kilitli olduğu için dönem yeniden açılamaz; düzeltmeler açık aya işlenir ve sonraki yıl sonu dosyasında listelenir.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (paths.isEmpty)
              const Text('Bu borç için uygulanabilir düzeltme yolu bulunmuyor.')
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: paths.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final path = paths[index];
                    final descriptor = CorrectionPathDescriptor.describe(path);
                    final location = onSelectPath == null
                        ? null
                        : correctionLocationTr(path, accountant: accountant);
                    return testId(
                      'correction_path_${descriptor.ruleCode}',
                      ListTile(
                        title: Text(descriptor.titleTr),
                        // The approval tag sits below so the text keeps the full width.
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              location == null
                                  ? descriptor.descriptionTr
                                  : '${descriptor.descriptionTr}\n$location',
                            ),
                            // Information only, not a control (#1722).
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs,
                              ),
                              child: SpStatusBadge(
                                label: descriptor.approvalBadgeTr,
                                tone: SpTone.neutral,
                              ),
                            ),
                          ],
                        ),
                        onTap: onSelectPath == null || location != null
                            ? null
                            : () => onSelectPath!(path),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
