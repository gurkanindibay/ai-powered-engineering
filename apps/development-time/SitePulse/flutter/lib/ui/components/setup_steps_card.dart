import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../testing/test_id.dart';

/// A new site: no amount, no debt and no accrual in any period (#1741).
bool hasNothingBilled(
  ComplexCollectionSummary summary,
  List<DuesPeriodItem> periods,
) =>
    summary.totalExpected == Decimal.zero &&
    summary.totalAdvanceBalance == Decimal.zero &&
    summary.olderDebtTotal == Decimal.zero &&
    periods.every((p) => p.accruedUnitsCount == 0);

/// What a manager does first on a site that has billed nothing yet (#1741).
class SetupStepsCard extends StatelessWidget {
  const SetupStepsCard({super.key, this.onOpenDues});

  final VoidCallback? onOpenDues;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.lg),
    child: testId(
      'cockpit_setup_guidance',
      SpGuidanceCard(
        icon: Icons.checklist,
        title: 'Kurulum adımları',
        message:
            'Henüz hiç tahakkuk yapılmadı. Sırasıyla: 1) Daireleri ekleyin, '
            '2) Kişileri ekleyin, 3) Aidat planını (daire tipi tarifeleri) '
            'tanımlayın, 4) İlk tahakkuku yapın.',
        action: onOpenDues == null
            ? null
            : testId(
                'cockpit_setup_open_dues',
                TextButton(
                  key: const Key('cockpit_setup_open_dues'),
                  onPressed: onOpenDues,
                  child: const Text('Aidat Yönetimine Git'),
                ),
              ),
      ),
    ),
  );
}
