import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/unit_state.dart';

import '../../l10n/app_strings.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import '../design_system/sp_feedback.dart';
import 'tenant_approval_page.dart';

/// Approves a pending application. A tenant approval changes who lives in the
/// flat, so it first asks for confirmation and the move-in date.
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

  Future<void> _approve() async {
    setState(() => _submitting = true);
    try {
      DateTime? moveInDate;
      if (widget.request.isResident) {
        moveInDate = await _confirmTenant();
        if (moveInDate == null) return;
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
