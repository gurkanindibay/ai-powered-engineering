import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/unit_state.dart';

import '../../l10n/app_strings.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import '../design_system/sp_feedback.dart';
import 'tenant_approval_page.dart';

/// Approves a pending application after showing the expected flat changes.
class ApproveRegistrationButton extends StatefulWidget {
  const ApproveRegistrationButton({
    super.key,
    required this.request,
    required this.homeOwners,
    required this.loadHomeOwners,
    required this.occupancyState,
    required this.approve,
  });

  final RegistrationRequestItem request;
  final List<HomeOwnerItem> Function() homeOwners;
  final Future<void> Function() loadHomeOwners;
  final Future<UnitOccupancyState?> Function(String unitId) occupancyState;
  final Future<void> Function(DateTime? moveInDate) approve;

  @override
  State<ApproveRegistrationButton> createState() =>
      _ApproveRegistrationButtonState();
}

class _ApproveRegistrationButtonState extends State<ApproveRegistrationButton> {
  bool _submitting = false;

  /// The move-in date, or null when the manager cancels.
  Future<DateTime?> _confirmTenant() async {
    final request = widget.request;
    if (applicationUnit(widget.homeOwners(), request) == null) {
      await widget.loadHomeOwners();
    }
    final unit = applicationUnit(widget.homeOwners(), request);
    final state = unit == null
        ? null
        : await widget.occupancyState(unit.unitId);
    if (!mounted) return null;
    return AppFullscreenPage.push<DateTime>(
      context: context,
      builder: (_) => TenantApprovalPage(
        request: request,
        unit: unit,
        serverToday: state?.today,
      ),
    );
  }

  String _occupantLabel(HomeOwnerItem unit, String owner) {
    if (unit.isTenantOccupied) return unit.tenantFullName ?? 'kiracı';
    if (unit.isVacant) return 'daire boş';
    return owner.isEmpty ? 'bilinmiyor' : owner;
  }

  Future<bool> _confirmOwner() async {
    final request = widget.request;
    if (applicationUnit(widget.homeOwners(), request) == null) {
      await widget.loadHomeOwners();
    }
    if (!mounted) return false;
    final unit = applicationUnit(widget.homeOwners(), request);
    final owner = unit?.ownerFullName.trim() ?? '';
    final before = unit == null
        ? 'Dairenin kayıtlı durumu alınamadı.'
        : 'Kat maliki: ${owner.isEmpty ? 'kayıtlı değil' : owner}\n'
              'Oturan: ${_occupantLabel(unit, owner)}';
    final result = await AppFullscreenPage.pushConfirmation(
      context: context,
      title: 'Kat maliki başvurusunu onayla',
      message:
          '${request.flatDesc}\n\nŞu an\n$before\n\n'
          'Onaylanırsa\n${request.fullName} kat maliki ve oturan olarak '
          'site tarihine göre bugünden itibaren kaydedilir; giriş hesabı oluşturulur. Kayıtlı durum bu işleme '
          'uygun değilse başvuru reddedilir.',
      confirmLabel: 'Onayla',
      confirmColor: AppColors.successFill,
      confirmId: 'btn_confirm_owner_approval',
      cancelId: 'btn_cancel_owner_approval',
    );
    return result == true;
  }

  Future<void> _approve() async {
    setState(() => _submitting = true);
    try {
      DateTime? moveInDate;
      if (widget.request.isResident) {
        moveInDate = await _confirmTenant();
        if (moveInDate == null) return;
      } else if (!await _confirmOwner()) {
        return;
      }
      await widget.approve(moveInDate);
    } catch (error) {
      if (mounted) {
        SpToast.error(
          context,
          AppStrings.registrationApprovalErrorMessage(error),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => testId(
    'btn_approve_${widget.request.id}',
    ElevatedButton.icon(
      onPressed: _submitting ? null : _approve,
      icon: const Icon(Icons.check, size: 16),
      label: const Text('Onayla & Şifre Üret', style: TextStyle(fontSize: 12)),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.successFill,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
  );
}
