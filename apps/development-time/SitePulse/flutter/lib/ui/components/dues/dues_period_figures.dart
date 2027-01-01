import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../testing/test_id.dart';
import '../tr_formats.dart';

Widget buildPeriodFigures(
  BuildContext context,
  DuesPeriodItem period,
  DuesPeriodCollection? figures,
  void Function(String)? onOpenCollections,
) {
  if (figures == null) return const SizedBox.shrink();
  final closed = period.periodStatus.hasCloseHistory;
  final theme = Theme.of(context);
  Widget figure(String key, String label, Widget value) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: 120),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.labelSmall),
        testId('period_${key}_${period.id}', value),
      ],
    ),
  );
  Widget money(Decimal value) => Text(formatTry(value));
  return Wrap(
    spacing: AppSpacing.md,
    runSpacing: AppSpacing.xs,
    children: [
      figure('accrued', 'Tahakkuk', money(figures.accrued)),
      figure(
        'collected_by_close',
        closed ? 'Kapanışa kadar tahsil' : 'Tahsil edilen',
        money(figures.collectedByClose),
      ),
      if (closed) ...[
        figure(
          'collected_after_close',
          'Kapanıştan sonra tahsil edilen',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              money(figures.collectedAfterClose),
              Text(
                'Tahsil edilen gecikme bedeli: ${formatTry(figures.lateFeesAfterClose)}',
              ),
              Text(
                'Tahakkuk eden gecikme bedeli (net): ${formatTry(figures.chargedLateFeesAfterClose)}',
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ),
        figure(
          'corrections_after_close',
          'Kapanış sonrası düzeltme',
          money(figures.correctionsAfterClose),
        ),
      ],
      figure('open_today', 'Bugün açık', money(figures.currentOutstanding)),
      figure(
        'collected_percent',
        '% tahsil',
        Text(trRate(figures.collectedPercent)),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Borçlu daire', style: theme.textTheme.labelSmall),
            testId(
              'period_units_owing_${period.id}',
              TextButton(
                key: Key('period_units_owing_${period.id}'),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  alignment: Alignment.centerLeft,
                  textStyle: theme.textTheme.bodyMedium,
                ),
                onPressed: onOpenCollections == null
                    ? null
                    : () => onOpenCollections(period.periodName),
                child: Text('${figures.unitsOwing}'),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
