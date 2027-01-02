import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/household_relationship.dart';

import '../../../domain/logging/app_logger.dart';

import '../../../l10n/app_strings.dart';
import '../../../l10n/occupancy_strings.dart';
import '../../../testing/test_id.dart';
import '../../components/sp_dialog_pages.dart';
import '../../design_system/sp_feedback.dart';
import '../../residents/resident_household_member_page.dart';
import '../dashboard_controller.dart';

/// Household members of the active unit, with add, invite and remove actions.
///
/// Each action follows the server's permissions, so nobody is offered one it
/// answers with 403. A tenant may not read the members either and sees a note.
class UnitHouseholdCard extends StatelessWidget {
  final DashboardController controller;

  const UnitHouseholdCard({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final residents = controller.unitResidents;
    final session = controller.userSession;
    final canManage = controller.canManageHousehold;
    final canInvite = controller.canInviteToActiveHousehold;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.people_outline,
                    color: AppColors.accentCyan,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      controller.activeUnit.block.trim().isNotEmpty ||
                              controller.activeUnit.unitNo > 0
                          ? 'Hane Sakinleri (${unitLabel(controller.activeUnit.block, controller.activeUnit.unitNo)})'
                          : 'Hane Sakinleri',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              if (canManage || canInvite)
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (canManage)
                      testId(
                        'btn_manual_add_resident',
                        ElevatedButton.icon(
                          key: const Key('btn_manual_add_resident'),
                          onPressed: () => showResidentHouseholdMemberPage(
                            context,
                            controller,
                          ),
                          icon: const Icon(
                            SpIcons.personAdd,
                            size: 13,
                            color: Colors.white,
                          ),
                          label: const Text(
                            'Sakin Ekle',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryFill,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                    if (canInvite)
                      testId(
                        'btn_invite_resident_link',
                        OutlinedButton.icon(
                          key: const Key('btn_invite_resident_link'),
                          onPressed: () => controller.generateUnitInviteLink(),
                          icon: const Icon(
                            Icons.share,
                            size: 13,
                            color: AppColors.accentOrange,
                          ),
                          label: Text(
                            'Davet Linki',
                            style: TextStyle(
                              color: AppColors.warningText(context),
                              fontSize: 12,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(
                              color: AppColors.accentOrange,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (session.hasPermission('UNIT_INVITE_CO_RESIDENT') && !canInvite)
            Text(
              controller.residentDashboardLoad.householdIsActive(controller.activeUnit.id) == false
                  ? 'Bu dairede aktif hane bulunmadığı için davet oluşturulamaz.'
                  : 'Hane durumu doğrulanamadığı için davet şu anda kullanılamıyor.',
              style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
            ),
          if (controller.isAuthenticated &&
              (controller.activeUnit.id.isNotEmpty || controller.isTestMode) &&
              session.hasPermission('UNIT_MANAGE_HOUSEHOLD'))
            _UnitTenantTile(
              key: ValueKey(controller.activeUnit.id),
              load: () => controller.residentsController.unitTenant(
                controller.activeUnit.id,
              ),
            ),
          if (!canManage)
            testId(
              'household_owner_only_note',
              Text(
                'Hane sakinlerini yalnızca ev sahibi görüntüleyebilir ve yönetebilir.',
                key: const Key('household_owner_only_note'),
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 12,
                ),
              ),
            )
          else if (residents.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              alignment: Alignment.center,
              child: Column(
                children: [
                  Icon(
                    Icons.group_outlined,
                    size: 36,
                    color: AppColors.textSecondary(context)
                        .withValues(alpha: 0.5),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Henüz kayıtlı hane sakini bulunmuyor.',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    canInvite
                        ? 'Yukarıdaki "Sakin Ekle" veya "Davet Linki" butonlarını kullanarak hane sakinlerinizi ekleyebilirsiniz.'
                        : 'Yukarıdaki "Sakin Ekle" butonunu kullanarak hane sakinlerinizi ekleyebilirsiniz.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSecondary(context)
                          .withValues(alpha: 0.8),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          if (canManage)
            ...residents.map(
              (r) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border(context)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.fullName,
                            style: TextStyle(
                              color: AppColors.textPrimary(context),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            HouseholdRelationship.labelFor(r.relationship),
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: 12,
                            ),
                          ),
                          if (r.phone.isNotEmpty || r.email.isNotEmpty)
                            Text(
                              [
                                if (r.phone.isNotEmpty) r.phone,
                                if (r.email.isNotEmpty) r.email,
                              ].join(' • '),
                              style: TextStyle(
                                color: AppColors.textSecondary(context),
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        runSpacing: 4,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: r.isOwner
                                  ? AppColors.accentCyan.withValues(alpha: 0.15)
                                  : AppColors.card(context),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              r.isOwner ? 'Malik' : 'Sakin',
                              style: TextStyle(
                                color: r.isOwner
                                    ? AppColors.primaryText(context)
                                    : AppColors.textSecondary(context),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (!r.isOwner) ...[
                            const SizedBox(width: 4),
                            testId(
                              'btn_delete_resident_${r.id}',
                              IconButton(
                                key: Key('btn_delete_resident_${r.id}'),
                                icon: const Icon(
                                  SpIcons.delete,
                                  size: 18,
                                  color: AppColors.accentRed,
                                ),
                                tooltip: 'Sakini Sil',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                onPressed: () => _confirmDelete(context, r),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context, UnitResidentMember member) {
    showSpPage<Object?>(
      context: context,
      builder: (ctx) => SpAlertPage(
        backgroundColor: AppColors.surface(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Hane Sakinini Sil',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: Text(
          '${member.fullName} kişisini hane sakinlerinden kaldırmak istediğinize emin misiniz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(AppStrings.cancel),
          ),
          testId(
            'btn_confirm_delete_resident',
            ElevatedButton(
              key: const Key('btn_confirm_delete_resident'),
              onPressed: () async {
                Navigator.pop(ctx);
                final success = await controller.deleteHouseholdMember(
                  residentId: member.id,
                );
                if (success && context.mounted) {
                  SpToast.success(context, 'Hane sakini başarıyla kaldırıldı.');
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.dangerFill,
              ),
              child: const Text(
                AppStrings.delete,
                style: TextStyle(color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The flat's current tenant, read-only: name and move-in date only.
class _UnitTenantTile extends StatefulWidget {
  final Future<UnitTenant?> Function() load;

  const _UnitTenantTile({super.key, required this.load});

  @override
  State<_UnitTenantTile> createState() => _UnitTenantTileState();
}

class _UnitTenantTileState extends State<_UnitTenantTile> {
  late final Future<UnitTenant?> _tenant = widget.load().catchError((
    Object error,
  ) {
    AppLogger.warn(
      'Unit tenant request failed',
      tag: 'Household',
      error: error,
    );
    return null;
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<UnitTenant?>(
    future: _tenant,
    builder: (context, snapshot) {
      final tenant = snapshot.data;
      if (tenant == null) return const SizedBox.shrink();
      final since = tenant.moveInDate;
      return testId(
        'household_tenant',
        ListTile(
          key: const Key('household_tenant'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.key_outlined),
          title: Text(OccupancyStrings.unitTenantName(tenant.fullName)),
          subtitle: since == null
              ? null
              : Text(
                  OccupancyStrings.unitTenantSince(
                    DateFormat('dd.MM.yyyy').format(since),
                  ),
                ),
        ),
      );
    },
  );
}
