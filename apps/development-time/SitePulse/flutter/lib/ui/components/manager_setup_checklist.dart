import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../testing/test_id.dart';
import '../features/opening_balances/widgets/opening_setup_tile.dart';

/// Day-one 4-step setup checklist shown on the manager cockpit before any flats
/// or dues exist.
class ManagerSetupChecklist extends StatelessWidget {
  final bool hasHouseTypes;
  final bool hasUnits;
  final bool hasResidents;
  final bool hasFirstAccrual;
  final VoidCallback? onManageHouseTypesTap;
  final VoidCallback? onManageUnitsTap;
  final VoidCallback? onImportResidentsTap;
  final VoidCallback? onFirstAccrualTap;
  final VoidCallback? onOpeningBalancesClosed;

  const ManagerSetupChecklist({
    super.key,
    required this.hasHouseTypes,
    required this.hasUnits,
    required this.hasResidents,
    required this.hasFirstAccrual,
    this.onManageHouseTypesTap,
    this.onManageUnitsTap,
    this.onImportResidentsTap,
    this.onFirstAccrualTap,
    this.onOpeningBalancesClosed,
  });

  @override
  Widget build(BuildContext context) {
    final steps = [
      (
        id: 'setup_step_house_types',
        done: hasHouseTypes,
        title: '1. Daire tiplerini tanımlayın',
        subtitle: 'Aidat tutarlarını belirleyen daire tiplerini oluşturun.',
        onTap: onManageHouseTypesTap,
      ),
      (
        id: 'setup_step_units',
        done: hasUnits,
        title: '2. Blok ve daireleri ekleyin',
        subtitle: 'Sitedeki blokları ve bağımsız bölümleri toplu ekleyin.',
        onTap: onManageUnitsTap,
      ),
      (
        id: 'setup_step_residents',
        done: hasResidents,
        title: '3. Malik ve sakinleri içe aktarın',
        subtitle: 'Excel/CSV ile veya tek tek sakin kayıtlarını tamamlayın.',
        onTap: onImportResidentsTap,
      ),
      (
        id: 'setup_step_first_accrual',
        done: hasFirstAccrual,
        title: '4. İlk aidat tahakkukunu başlatın',
        subtitle: 'İlk dönemin aidat borçlarını oluşturup tahsilatı izleyin.',
        onTap: onFirstAccrualTap,
      ),
    ];

    final completed = steps.where((s) => s.done).length;
    return testId(
      'manager_setup_checklist',
      Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: Material(
          color: AppColors.card(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: AppColors.border(context)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Başlangıç kurulumu ($completed/4)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Sitenizi kullanıma hazırlamak için aşağıdaki adımları sırayla tamamlayın.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary(context),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                for (final step in steps) ...[
                  // Offered before the first month is billed (SPEC-010 §4).
                  if (step.id == 'setup_step_first_accrual' && !hasFirstAccrual)
                    OpeningSetupTile(onClosed: onOpeningBalancesClosed),
                  testId(
                    step.id,
                    ListTile(
                      key: Key(step.id),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(
                        step.done
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: step.done
                            ? AppColors.successText(context)
                            : AppColors.textSecondary(context),
                      ),
                      title: Text(step.title),
                      subtitle: Text(step.subtitle),
                      trailing: step.onTap == null
                          ? null
                          : const Icon(Icons.chevron_right),
                      onTap: step.onTap,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
