import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';

import '../../../../testing/test_id.dart';
import '../view_models/opening_balances_controller.dart';
import '../views/opening_csv_page.dart';
import '../views/opening_flat_page.dart';
import 'opening_late_debt_hint.dart';
import 'opening_labels.dart';

/// Step 3: every flat with its debts or credit, and the CSV upload (OB-6, OB-8).
class OpeningUnitsStep extends StatelessWidget {
  const OpeningUnitsStep({super.key, required this.controller});

  final OpeningBalancesController controller;

  Future<void> _editFlat(BuildContext context, OpeningUnit unit) async {
    final lines = await AppFullscreenPage.push<List<OpeningLine>>(
      context: context,
      builder: (_) => OpeningFlatPage(
        unit: unit,
        lines: controller.linesOf(unit.unitId),
        openingDate: controller.openingDate!,
      ),
    );
    if (lines != null) controller.replaceLines({unit.unitId: lines});
  }

  Future<void> _upload(BuildContext context) async {
    final lines = await AppFullscreenPage.push<List<OpeningLine>>(
      context: context,
      builder: (_) => OpeningCsvPage(
        units: controller.units,
        openingDate: controller.openingDate!,
      ),
    );
    if (lines == null) return;
    final byUnit = <String, List<OpeningLine>>{};
    for (final line in lines) {
      byUnit.putIfAbsent(line.unitId, () => []).add(line);
    }
    controller.replaceLines(byUnit);
  }

  String _subtitle(List<OpeningLine> lines) {
    if (lines.isEmpty) return 'Borç veya alacak yok';
    Decimal sum(bool debt) => lines
        .where((line) => line.isDebt == debt)
        .fold(Decimal.zero, (total, line) => total + line.total);
    final debts = sum(true);
    final credits = sum(false);
    return [
      if (debts > Decimal.zero) 'Borç ${formatTry(debts)}',
      if (credits > Decimal.zero) 'Alacak ${formatTry(credits)}',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      testId(
        'opening_csv',
        OutlinedButton.icon(
          key: const Key('opening_csv'),
          icon: const Icon(Icons.upload_file_outlined),
          label: const Text('CSV ile yükle'),
          onPressed: () => _upload(context),
        ),
      ),
      OpeningLateDebtHint(controller: controller),
      const SizedBox(height: AppSpacing.sm),
      if (controller.units.isEmpty)
        const Text('Önce blok ve daireleri ekleyin.'),
      for (final unit in controller.units)
        testId(
          'opening_unit_${unit.unitId}',
          ListTile(
            key: Key('opening_unit_${unit.unitId}'),
            contentPadding: EdgeInsets.zero,
            title: Text(openingUnitLabel(unit)),
            subtitle: Text(_subtitle(controller.linesOf(unit.unitId))),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _editFlat(context, unit),
          ),
        ),
    ],
  );
}
