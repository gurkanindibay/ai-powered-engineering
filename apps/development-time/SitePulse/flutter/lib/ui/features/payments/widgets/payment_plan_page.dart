import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../../testing/test_id.dart';

String _debtorLabel(String debtorType) =>
    debtorType == 'TENANT' ? 'Kiracı' : 'Kat Maliki';

/// Full-screen form for creating a payment plan with an eligible second
/// approver (four-eyes).
class PaymentPlanPage extends StatefulWidget {
  final CollectionsDebtorRow row;
  final PaymentsPhase3Repository repository;
  const PaymentPlanPage({
    super.key,
    required this.row,
    required this.repository,
  });

  @override
  State<PaymentPlanPage> createState() => _PaymentPlanPageState();
}

class _PaymentPlanPageState extends State<PaymentPlanPage> {
  int _count = 3;
  late DateTime _firstDue = DateTime.now().add(const Duration(days: 7));
  List<PaymentPlanApprover> _approvers = const [];
  PaymentPlanApprover? _selectedApprover;
  bool _loadingApprovers = true;
  Object? _approversError;
  bool _submitting = false;
  Object? _submitError;

  @override
  void initState() {
    super.initState();
    _loadApprovers();
  }

  Future<void> _loadApprovers() async {
    setState(() {
      _loadingApprovers = true;
      _approversError = null;
    });
    try {
      final approvers = await widget.repository.paymentPlanApprovers();
      if (!mounted) return;
      setState(() {
        _approvers = approvers;
        _selectedApprover =
            approvers.any((a) => a.id == _selectedApprover?.id)
            ? _selectedApprover
            : null;
        _loadingApprovers = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _approversError = error;
        _loadingApprovers = false;
      });
    }
  }

  Future<void> _pickApprover() async {
    final picked = await showSpSelection<PaymentPlanApprover>(
      context: context,
      title: 'Onaylayan yönetici',
      options: _approvers,
      labelOf: (a) => a.fullName,
      subtitleOf: (a) => a.roleLabel,
      selected: _selectedApprover,
      idOf: (a) => 'option_plan_approver_${a.id}',
      searchable: _approvers.length > 5,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _selectedApprover = picked;
      _submitError = null;
    });
  }

  Future<void> _submit() async {
    final approver = _selectedApprover;
    if (approver == null || _submitting) return;
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      await widget.repository.createPaymentPlan(
        widget.row.unitId,
        debtorType: widget.row.debtorType,
        installmentCount: _count,
        firstDueDate: _firstDue,
        approvedBy: approver.id,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = error;
      });
    }
  }

  Widget _approverSection(BuildContext context) {
    if (_loadingApprovers) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(),
      );
    }
    if (_approversError != null) {
      return testId(
        'plan_approvers_error',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Uygun onaylayanlar yüklenemedi: ${AppStrings.userErrorMessage(_approversError!)}',
              style: TextStyle(color: AppColors.dangerText(context)),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _loadApprovers,
              child: const Text('Tekrar dene'),
            ),
          ],
        ),
      );
    }
    if (_approvers.isEmpty) {
      return testId(
        'plan_no_approvers_notice',
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.warningText(context).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: AppColors.warningText(context).withValues(alpha: 0.4),
            ),
          ),
          child: Text(
            'Taksit planı için sizden farklı bir site yöneticisi veya denetçi '
            'onayı gerekir. Bu sitede uygun ikinci onaylayan bulunmadığı için '
            'şu anda taksit planı oluşturulamaz.',
            style: TextStyle(color: AppColors.textPrimary(context)),
          ),
        ),
      );
    }
    return testId(
      'field_plan_approver',
      OutlinedButton.icon(
        key: const Key('field_plan_approver'),
        icon: const Icon(Icons.person_outline, size: 18),
        label: Text(
          _selectedApprover?.displayLabel ??
              'Onaylayan yönetici veya denetçi seçin',
        ),
        onPressed: _submitting ? null : _pickApprover,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SpDialogPage(
      title:
          'Taksit planı · ${widget.row.unitLabel} · ${_debtorLabel(widget.row.debtorType)}',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.screenGutter),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.row.residentName} (${_debtorLabel(widget.row.debtorType)}) için açık borç '
              '${formatTry(widget.row.planOutstanding)} eşit taksitlere bölünür. '
              'Planı oluşturandan farklı ikinci bir yönetici onaylamalıdır.',
            ),
            const SizedBox(height: 12),
            testId(
              'field_plan_count',
              DropdownButtonFormField<int>(
                key: const Key('field_plan_count'),
                initialValue: _count,
                decoration: const InputDecoration(labelText: 'Taksit sayısı'),
                items: [
                  for (var n = 2; n <= 12; n++)
                    DropdownMenuItem(value: n, child: Text('$n taksit')),
                ],
                onChanged: _submitting
                    ? null
                    : (v) => setState(() => _count = v ?? _count),
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'btn_plan_first_due',
              OutlinedButton.icon(
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(
                  'İlk taksit: ${_firstDue.toIso8601String().substring(0, 10)}',
                ),
                onPressed: _submitting
                    ? null
                    : () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _firstDue,
                          firstDate: DateTime.now(),
                          lastDate: DateTime.now().add(
                            const Duration(days: 365),
                          ),
                        );
                        if (picked != null) setState(() => _firstDue = picked);
                      },
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Onaylayan yönetici',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            _approverSection(context),
            if (_submitError != null) ...[
              const SizedBox(height: 12),
              testId(
                'plan_submit_error',
                Text(
                  AppStrings.userErrorMessage(_submitError!),
                  style: TextStyle(color: AppColors.dangerText(context)),
                ),
              ),
            ],
            const SizedBox(height: 12),
            testId(
              'btn_plan_submit',
              FilledButton(
                key: const Key('btn_plan_submit'),
                onPressed:
                    _selectedApprover == null || _submitting ? null : _submit,
                child: Text(
                  _submitting ? 'Oluşturuluyor...' : 'Planı oluştur',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
