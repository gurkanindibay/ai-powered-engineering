import 'package:flutter/material.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/household_relationship.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';

import '../../l10n/app_strings.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import '../dashboard/dashboard_controller.dart';
import 'household_relationship_items.dart';

/// Resident self-service: a home owner or resident adds a person who lives in their own unit.
///
/// This is the one page outside [SpPersonForm] that takes a person's name, phone and email as
/// text (REQ-042 exemption, guarded by `flutter_reuse_inventory.py` rule `person-inputs`):
/// residents have no access to the site person directory, so they cannot use the shared
/// person picker. Managers add household members from the unit workspace with `SpPersonField`.
void showResidentHouseholdMemberPage(
  BuildContext hostContext,
  DashboardController controller,
) {
  final effectiveBlock = controller.activeUnit.block.isNotEmpty
      ? controller.activeUnit.block
      : 'A';
  final effectiveUnitNo = controller.activeUnit.unitNo > 0
      ? controller.activeUnit.unitNo
      : 1;
  final effectiveUnitId = controller.activeUnit.id.isNotEmpty
      ? controller.activeUnit.id
      : 'd-$effectiveUnitNo';

  final nameCtrl = TextEditingController();
  final phoneCtrl = TextEditingController();
  final emailCtrl = TextEditingController();
  String selectedRelationship = HouseholdRelationship.spouse.code;
  bool isSaving = false;
  String? nameError;
  String? generalError;

  AppFullscreenPage.push<Object?>(
    context: hostContext,
    builder: (ctx) => StatefulBuilder(
      builder: (context, setDialogState) {
        Future<void> saveMember() async {
          // Enter reaches this even while the button is disabled.
          if (isSaving) return;
          final name = nameCtrl.text.trim();
          if (name.isEmpty) {
            setDialogState(() {
              nameError = 'Ad Soyad zorunludur.';
            });
            return;
          }
          setDialogState(() {
            isSaving = true;
            generalError = null;
            nameError = null;
          });

          try {
            final messenger = ScaffoldMessenger.of(hostContext);
            final ok = await controller.addHouseholdMember(
              unitId: effectiveUnitId,
              block: effectiveBlock,
              unitNo: effectiveUnitNo,
              fullName: name,
              phone: phoneCtrl.text.trim(),
              email: emailCtrl.text.trim().isNotEmpty
                  ? emailCtrl.text.trim()
                  : 'sakin.$effectiveUnitNo@example.com',
              relationship: selectedRelationship,
            );

            if (ok && ctx.mounted) {
              Navigator.pop(ctx);
              SpToast.showOn(
                messenger,
                'Hane sakini başarıyla eklendi.',
                ToastKind.success,
              );
            } else if (ctx.mounted) {
              setDialogState(() {
                isSaving = false;
                generalError = 'Kayıt sırasında bir hata oluştu.';
              });
            }
          } catch (e) {
            if (ctx.mounted) {
              setDialogState(() {
                isSaving = false;
                generalError = AppStrings.userErrorMessage(e);
              });
            }
          } finally {
            if (ctx.mounted && isSaving) {
              setDialogState(() => isSaving = false);
            }
          }
        }

        return AppFullscreenPage(
          title: 'Yeni Hane Sakini Ekle',
          subtitle:
              '${unitLabel(effectiveBlock, effectiveUnitNo)} • Birlikte Yaşayan Kişi',
          icon: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.accentPurple.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              SpIcons.personAdd,
              color: AppColors.accentPurple,
              size: 20,
            ),
          ),
          bottomBar: AppFullscreenPage.buildBottomBar(
            context: ctx,
            children: [
              OutlinedButton(
                onPressed: isSaving ? null : () => Navigator.pop(ctx),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textSecondary(context),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(AppStrings.cancel),
              ),
              testId(
                'household_save_button',
                ElevatedButton(
                  key: const Key('household_save_button'),
                  onPressed: isSaving ? null : saveMember,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accentPurple,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          AppStrings.save,
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                ),
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (generalError != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.accentRed.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.accentRed),
                    ),
                    child: Text(
                      generalError!,
                      style: TextStyle(
                        color: AppColors.dangerText(context),
                        fontSize: 13,
                      ),
                    ),
                  ),
                Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.card(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.apartment,
                        color: AppColors.accentCyan,
                        size: 24,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${blockLabel(effectiveBlock)} • Daire $effectiveUnitNo',
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                testId(
                  'household_name_field',
                  TextFormField(
                    textInputAction: TextInputAction.next,
                    key: const Key('household_name_field'),
                    controller: nameCtrl,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Ad Soyad zorunludur.'
                        : null,
                    decoration: InputDecoration(
                      labelText: 'Ad Soyad *',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText: 'Örn: Ahmet Yılmaz',
                      errorText: nameError,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Yakınlık Derecesi / Rol',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 6),
                testId(
                  'household_relationship_field',
                  DropdownButtonFormField<String>(
                    key: const Key('household_relationship_field'),
                    value: selectedRelationship,
                    items: householdRelationshipItems(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => selectedRelationship = val);
                      }
                    },
                    decoration: InputDecoration(
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                testId(
                  'household_phone_field',
                  TextFormField(
                    textInputAction: TextInputAction.next,
                    key: const Key('household_phone_field'),
                    controller: phoneCtrl,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) =>
                        validateTrMobile(value, required: false),
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: 'Telefon Numarası',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText: 'Örn: 0532 123 45 67',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                testId(
                  'household_email_field',
                  TextFormField(
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => saveMember(),
                    key: const Key('household_email_field'),
                    controller: emailCtrl,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (value) =>
                        validatePersonEmail(value, required: false),
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: 'E-posta Adresi',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText: 'Örn: sakin@example.com',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
