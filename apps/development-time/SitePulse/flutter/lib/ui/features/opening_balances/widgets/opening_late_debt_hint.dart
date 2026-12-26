import 'package:flutter/material.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../../testing/test_id.dart';
import '../view_models/opening_balances_controller.dart';

/// Names the flats whose debts the opening date no longer allows.
class OpeningLateDebtHint extends StatelessWidget {
  const OpeningLateDebtHint({super.key, required this.controller});

  final OpeningBalancesController controller;

  @override
  Widget build(BuildContext context) {
    final hint = controller.lateDebtHint;
    if (hint == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: testId(
        'opening_late_debts',
        Text(
          hint,
          key: const Key('opening_late_debts'),
          style: TextStyle(color: AppColors.dangerText(context)),
        ),
      ),
    );
  }
}
