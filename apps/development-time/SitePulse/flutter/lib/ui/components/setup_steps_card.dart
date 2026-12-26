import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../testing/test_id.dart';

/// A new site: no amount, no debt and no accrual in any period (#1741).
///
/// [periodsKnown] must be true once the period list has been received. An
/// empty list that was never loaded (still loading, or the request failed)
/// says nothing about whether the site has billed.
bool hasNothingBilled(
  ComplexCollectionSummary summary,
  List<DuesPeriodItem> periods, {
  required bool periodsKnown,
}) =>
    periodsKnown &&
    summary.totalExpected == Decimal.zero &&
    summary.totalAdvanceBalance == Decimal.zero &&
    summary.olderDebtTotal == Decimal.zero &&
    periods.every((p) => p.accruedUnitsCount == 0);

/// What a manager does first on a site that has billed nothing yet (#1741).
///
/// Steps the site has already completed are marked, so finished work is not
/// presented again as a to-do.
class SetupStepsCard extends StatelessWidget {
  const SetupStepsCard({
    super.key,
    this.onOpenDues,
    this.hasFlats = false,
    this.hasPeople = false,
  });

  final VoidCallback? onOpenDues;
  final bool hasFlats;
  final bool hasPeople;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.lg),
    child: testId(
      'cockpit_setup_guidance',
      SpGuidanceCard(
        icon: Icons.checklist,
        title: 'Kurulum adımları',
        message: _message(),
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

  String _message() {
    final steps = <(String, bool)>[
      ('Daireleri ekleyin', hasFlats),
      ('Kişileri ekleyin', hasPeople),
      ('Aidat planını (daire tipi tarifeleri) tanımlayın', false),
      ('İlk tahakkuku yapın', false),
    ];
    final numbered = [
      for (var i = 0; i < steps.length; i++)
        '${i + 1}) ${steps[i].$1}${steps[i].$2 ? ' (tamamlandı)' : ''}',
    ].join(', ');
    return 'Henüz hiç tahakkuk yapılmadı. Sırasıyla: $numbered.';
  }
}
