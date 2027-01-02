import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../components/site_today.dart';
import '../../../../testing/test_id.dart';
import '../../../components/tr_formats.dart';

String _debtorLabel(String debtorType) =>
    debtorType == 'TENANT' ? 'Kiracı' : 'Kat Maliki';

DateTime _addMonths(DateTime date, int months) {
  final totalMonths = (date.year * 12 + (date.month - 1)) + months;
  final year = totalMonths ~/ 12;
  final month = (totalMonths % 12) + 1;
  final lastDay = DateUtils.getDaysInMonth(year, month);
  final day = date.day > lastDay ? lastDay : date.day;
  return DateTime(year, month, day);
}

/// Computes the exact monthly installment preview matching backend
/// `sitepulse_domain::domain::installments::schedule` (equal kuruş split with
/// remainder assigned 1 kuruş each to earlier installments).
@visibleForTesting
List<({int seq, DateTime dueDate, Decimal amount})> previewInstallmentSchedule(
  Decimal total,
  int count,
  DateTime firstDue,
) {
  if (count < 2 || total <= Decimal.zero) return const [];
  final cents = (total * Decimal.fromInt(100)).round().toBigInt();
  final divisor = BigInt.from(count);
  final base = cents ~/ divisor;
  final remainder = (cents % divisor).toInt();
  return [
    for (var i = 0; i < count; i++)
      (
        seq: i + 1,
        dueDate: _addMonths(firstDue, i),
        amount: Decimal.fromBigInt(
          base + (i < remainder ? BigInt.one : BigInt.zero),
        ).shift(-2),
      ),
  ];
}

/// Full-screen form for submitting a payment plan for second-person approval
/// (four-eyes, #1853).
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
  /// The server's date once loaded, the device date until then.
  DateTime _today = DateUtils.dateOnly(DateTime.now());
  late DateTime _firstDue = _today.add(const Duration(days: 7));
  bool _firstDuePicked = false;
  List<PaymentPlanApprover>? _approvers;
  bool _submitting = false;
  Object? _submitError;

  @override
  void initState() {
    super.initState();
    _loadApprovers();
    _applySiteToday();
  }

  Future<void> _applySiteToday() async {
    final today = await loadSiteToday();
    if (today == null || !mounted) return;
    setState(() {
      _today = today;
      if (!_firstDuePicked) {
        _firstDue = today.add(const Duration(days: 7));
      }
    });
  }

  Future<void> _loadApprovers() async {
    try {
      final approvers = await widget.repository.paymentPlanApprovers();
      if (!mounted) return;
      setState(() => _approvers = approvers);
    } catch (_) {
      // Informational only; submitting for approval still works without it.
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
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

  @override
  Widget build(BuildContext context) {
    final approvers = _approvers;
    final schedule = previewInstallmentSchedule(
      widget.row.planOutstanding,
      _count,
      _firstDue,
    );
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
              'Plan, ikinci bir yönetici veya denetçi Ödeme planları listesinde '
              'onaylayana kadar yürürlüğe girmez.',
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
                  'İlk taksit: ${trDay(_firstDue.toIso8601String())}',
                ),
                onPressed: _submitting
                    ? null
                    : () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _firstDue,
                          firstDate: _today,
                          lastDate: _today.add(const Duration(days: 365)),
                        );
                        if (picked != null) {
                          setState(() {
                            _firstDuePicked = true;
                            _firstDue = picked;
                          });
                        }
                      },
              ),
            ),
            if (schedule.isNotEmpty) ...[
              const SizedBox(height: 12),
              testId(
                'plan_schedule_preview',
                Container(
                  key: const Key('plan_schedule_preview'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface(context),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Taksit önizlemesi',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      for (final item in schedule)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  '${item.seq}. taksit · ${trDay(item.dueDate.toIso8601String())}',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                formatTry(item.amount),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            if (approvers != null && approvers.isEmpty) ...[
              const SizedBox(height: 12),
              testId(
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
                    'Bu sitede sizden farklı bir site yöneticisi veya denetçi '
                    'bulunmuyor. Plan onaya gönderildiğinde onay için uygun '
                    'ikinci kişi gerekecektir.',
                    style: TextStyle(color: AppColors.textPrimary(context)),
                  ),
                ),
              ),
            ],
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
                onPressed: _submitting ? null : _submit,
                child: Text(
                  _submitting ? 'Gönderiliyor...' : 'Onaya gönder',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
