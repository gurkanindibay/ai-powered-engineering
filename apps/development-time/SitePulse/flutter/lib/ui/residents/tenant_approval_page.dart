import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';

import '../../l10n/app_strings.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import '../components/sp_effective_date_field.dart';

/// The recorded flat of a pending application, if the directory knows it.
HomeOwnerItem? applicationUnit(
  Iterable<HomeOwnerItem> homeOwners,
  RegistrationRequestItem request,
) {
  String code(String block) => block
      .toUpperCase()
      .replaceAll('BLOK', '')
      .replaceAll(RegExp(r'[^A-Z0-9]'), '');
  return homeOwners
      .where(
        (h) =>
            code(h.block) == code(request.block) && h.unitNo == request.unitNo,
      )
      .firstOrNull;
}

class TenantApprovalPage extends StatefulWidget {
  static const confirmId = 'btn_confirm_tenant_approval';
  static const dateId = 'tenant_approval_move_in_date';

  final RegistrationRequestItem request;
  final HomeOwnerItem? unit;
  final DateTime? serverToday;

  const TenantApprovalPage({
    super.key,
    required this.request,
    required this.unit,
    this.serverToday,
  });

  @override
  State<TenantApprovalPage> createState() => _TenantApprovalPageState();
}

class _TenantApprovalPageState extends State<TenantApprovalPage> {
  late DateTime _moveIn = widget.serverToday ?? DateTime.now();

  bool get _isCurrentTenant {
    final unit = widget.unit;
    if (unit == null || !unit.isTenantOccupied || unit.tenantPersonId == null) {
      return false;
    }
    final name = foldTurkish(unit.tenantFullName?.trim() ?? '');
    final email = unit.tenantEmail?.trim().toLowerCase() ?? '';
    return name.isNotEmpty &&
        name == foldTurkish(widget.request.fullName.trim()) &&
        (email.isEmpty || email == widget.request.email.trim().toLowerCase());
  }

  String get _before {
    final unit = widget.unit;
    if (unit == null) return 'Dairenin kayıtlı durumu alınamadı.';
    final owner = unit.ownerFullName.trim().isEmpty
        ? 'kayıtlı değil'
        : unit.ownerFullName;
    final occupant = unit.isTenantOccupied
        ? '${unit.tenantFullName ?? ''} (kiracı)'
        : unit.isVacant
        ? 'daire boş'
        : '$owner (kat maliki)';
    return 'Kat maliki: $owner\nOturan: $occupant';
  }

  String get _after {
    if (widget.unit?.isTenantOccupied ?? false) {
      if (_isCurrentTenant) {
        return 'Mevcut kiracı kaydı korunur. Başvuru bu kişiye bağlanır ve '
            'giriş hesabı oluşturulur. Oturma ve aidat kayıtları değişmez.';
      }
      return 'Dairede kayıtlı bir kiracı var; onay reddedilir. Önce daire '
          'kartından "Kiracı Değişikliği" veya tahliye işlemini yapın.';
    }
    final owner = widget.unit?.ownerFullName.trim() ?? '';
    final ownerLine = owner.isEmpty
        ? 'Kat maliki kaydı değişmez.'
        : '$owner kat maliki olarak kalır, ancak dairede oturuyor görünmez.';
    return 'Oturan: ${widget.request.fullName} (kiracı)\n$ownerLine\n'
        'Taşınma tarihinden sonraki işletme aidatları kiracıya, yatırım '
        'bedelleri kat malikine yazılır.';
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Kiracı başvurusunu onayla',
    subtitle: unitLabel(widget.request.block, widget.request.unitNo),
    bottomBar: AppFullscreenPage.buildBottomBar(
      context: context,
      children: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(AppStrings.cancel),
        ),
        testId(
          TenantApprovalPage.confirmId,
          ElevatedButton(
            key: const Key(TenantApprovalPage.confirmId),
            onPressed:
                (widget.unit?.isTenantOccupied ?? false) && !_isCurrentTenant
                ? null
                : () => Navigator.pop(context, _moveIn),
            child: const Text('Onayla'),
          ),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SpGuidanceCard(
          icon: Icons.home_outlined,
          tone: SpTone.neutral,
          title: 'Şu an',
          message: _before,
        ),
        const SizedBox(height: AppSpacing.md),
        SpGuidanceCard(
          icon: Icons.swap_horiz,
          tone: SpTone.warning,
          title: 'Onaydan sonra',
          message: _after,
        ),
        const SizedBox(height: AppSpacing.md),
        testId(
          TenantApprovalPage.dateId,
          SpEffectiveDateField(
            key: const Key(TenantApprovalPage.dateId),
            label: 'Taşınma Tarihi',
            value: _moveIn,
            lastDate: widget.serverToday,
            onChanged: (date) => setState(() => _moveIn = date),
          ),
        ),
      ],
    ),
  );
}
