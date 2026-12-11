import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';

import '../../../testing/test_id.dart';
import '../sp_dialog_pages.dart';

/// Chooses the budget the assembly adopts and the month it applies from
/// (TM-11). Renders nothing when no later budget is waiting for a decision.
class AssemblyBudgetSection extends StatelessWidget {
  const AssemblyBudgetSection({
    super.key,
    required this.budgets,
    required this.adoption,
    required this.onChanged,
  });

  final List<OperatingBudget> budgets;
  final AssemblyBudgetAdoption? adoption;
  final ValueChanged<AssemblyBudgetAdoption?> onChanged;

  static String _label(OperatingBudget budget) =>
      '${budget.fiscalYear} · ${budget.statusLabel} · '
      '${formatTry(budget.totalAnnualAmount)}';

  Future<void> _pickBudget(BuildContext context) async {
    final budget = await showSpSelection<OperatingBudget>(
      context: context,
      title: 'Bütçe seç',
      options: budgets,
      labelOf: _label,
      idOf: (budget) => 'assembly_budget_option_${budget.id}',
    );
    final month = budget?.months.firstOrNull;
    if (budget == null || month == null) return;
    onChanged(
      AssemblyBudgetAdoption(budgetId: budget.id, effectiveMonth: month),
    );
  }

  Future<void> _pickMonth(
    BuildContext context,
    OperatingBudget budget,
    AssemblyBudgetAdoption current,
  ) async {
    final month = await showSpSelection<String>(
      context: context,
      title: 'Geçerlilik ayı',
      options: budget.months,
      labelOf: (month) => month,
      idOf: (month) => 'assembly_budget_month_$month',
    );
    if (month == null) return;
    onChanged(
      AssemblyBudgetAdoption(
        budgetId: current.budgetId,
        effectiveMonth: month,
        correctEarlierMonths: current.correctEarlierMonths,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (budgets.isEmpty) return const SizedBox.shrink();
    final current = adoption;
    final selected = budgets
        .where((budget) => budget.id == current?.budgetId)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        const Text('Kabul edilen bütçe (isteğe bağlı)'),
        if (selected != null)
          InputChip(
            label: Text(_label(selected)),
            onDeleted: () => onChanged(null),
          ),
        testId(
          'assembly_budget_pick',
          TextButton(
            key: const Key('assembly_budget_pick'),
            onPressed: () => _pickBudget(context),
            child: const Text('Bütçe seç'),
          ),
        ),
        if (current != null && selected != null) ...[
          testId(
            'assembly_budget_month',
            TextButton(
              key: const Key('assembly_budget_month'),
              onPressed: () => _pickMonth(context, selected, current),
              child: Text('Geçerlilik ayı: ${current.effectiveMonth}'),
            ),
          ),
          testId(
            'assembly_budget_correct_earlier',
            SwitchListTile(
              key: const Key('assembly_budget_correct_earlier'),
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Karar önceki ayların da düzeltilmesini istiyor',
              ),
              value: current.correctEarlierMonths,
              onChanged: (value) => onChanged(
                AssemblyBudgetAdoption(
                  budgetId: current.budgetId,
                  effectiveMonth: current.effectiveMonth,
                  correctEarlierMonths: value,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// What the recorded decision's budget adoption did to the dues.
class AdoptedBudgetSummary extends StatelessWidget {
  const AdoptedBudgetSummary({super.key, required this.adopted});

  final AdoptedBudget adopted;

  @override
  Widget build(BuildContext context) => testId(
    'fiscal_year_adopted_budget',
    Text(
      'Bütçe: ${formatTry(adopted.totalAnnualAmount)} · '
      '${adopted.effectiveMonth} ayından geçerli · '
      '${adopted.adjustmentCount} düzeltme '
      '(ek borç ${formatTry(adopted.chargedTotal)}, '
      'alacak ${formatTry(adopted.creditedTotal)})',
      key: const Key('fiscal_year_adopted_budget'),
    ),
  );
}
