import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

import '../../../testing/test_id.dart';
import '../../components/money_breakdown_card.dart';
import '../../components/tr_formats.dart';

/// "Aylık tahsilat": one card per month, so figures line up on a phone (#1844).
class MonthlyCollectionRows extends StatelessWidget {
  const MonthlyCollectionRows({super.key, required this.months});

  final List<MonthlyKpi> months;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final m in months)
        testId(
          'kpi_${m.month}',
          MoneyBreakdownCard(
            title: trMonthLabel(m.month),
            amountLabel: 'Tahakkuk',
            amount: formatTry(m.principalDue),
            values: [
              ('Tahsilat oranı', trPercent(m.collectionRate)),
              ('Vadesinde tahsilat', trPercent(m.onTimeRate)),
              (
                'DSO (gün)',
                m.dsoDays?.toStringAsFixed(1).replaceAll('.', ',') ?? '—',
              ),
            ],
          ),
        ),
    ],
  );
}
