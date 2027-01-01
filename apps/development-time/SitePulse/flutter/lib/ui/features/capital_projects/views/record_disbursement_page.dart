import '../../../../testing/test_id.dart';

import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/validation/person_validators.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';

import '../../../../l10n/app_strings.dart';
import '../../../../l10n/capital_project_strings.dart';
import '../../../../l10n/presubmit_strings.dart';
import '../../../components/site_today.dart';
import '../../../components/sp_effective_date_field.dart';

typedef RecordCapitalDisbursementCallback =
    Future<CapitalContractorDisbursementItem?> Function(
      String projectId, {
      required String milestoneName,
      String? invoiceNumber,
      required Decimal amount,
      DateTime? disbursementDate,
      required String recipientName,
      required String recipientIban,
      String? paymentReference,
      String? disbursementMethod,
      String? notes,
    });

class RecordDisbursementModal extends StatefulWidget {
  final CapitalProjectItem? activeProject;
  final RecordCapitalDisbursementCallback recordCapitalDisbursement;
  final String projectId;

  const RecordDisbursementModal({
    super.key,
    required this.activeProject,
    required this.recordCapitalDisbursement,
    required this.projectId,
  });

  @override
  State<RecordDisbursementModal> createState() =>
      _RecordDisbursementModalState();
}

class _RecordDisbursementModalState extends State<RecordDisbursementModal> {
  final _formKey = GlobalKey<FormState>();
  final _milestoneController = TextEditingController();
  final _amountController = TextEditingController();
  final _recipientController = TextEditingController();
  final _ibanController = TextEditingController();
  final _invoiceController = TextEditingController();
  bool _isSubmitting = false;
  DateTime _paidOn =
      cachedSiteToday() ?? DateUtils.dateOnly(DateTime.now());
  DateTime? _siteToday = cachedSiteToday();
  bool _paidOnPicked = false;

  void _onAmountChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadSiteToday() async {
    final today = await loadSiteToday();
    if (!mounted || today == null) return;
    setState(() {
      _siteToday = today;
      if (!_paidOnPicked) _paidOn = today;
    });
  }

  @override
  void initState() {
    super.initState();
    _amountController.addListener(_onAmountChanged);
    _loadSiteToday();
    final p = widget.activeProject;
    final contractorName = p?.contractorName;
    if (contractorName != null) _recipientController.text = contractorName;
    final contractorIban = p?.contractorIban;
    if (contractorIban != null) _ibanController.text = contractorIban;
  }

  @override
  void dispose() {
    _amountController.removeListener(_onAmountChanged);
    _milestoneController.dispose();
    _amountController.dispose();
    _recipientController.dispose();
    _ibanController.dispose();
    _invoiceController.dispose();
    super.dispose();
  }

  Decimal _availableBalance(CapitalProjectItem project) {
    final rawAvailable = project.collectedAmount - project.disbursedAmount;
    return rawAvailable > Decimal.zero ? rawAvailable : Decimal.zero;
  }

  Widget _buildProjectBalanceCard(CapitalProjectItem project) {
    final available = _availableBalance(project);
    final entered = MoneyInput.parse(_amountController.text).amount;
    final excess = entered != null && entered > available
        ? entered - available
        : null;
    final tone = excess != null
        ? SpTone.danger
        : available > Decimal.zero
        ? SpTone.info
        : SpTone.warning;
    return testId(
      'disbursement_project_balance',
      SpGuidanceCard(
        key: const Key('disbursement_project_balance'),
        icon: Icons.account_balance_wallet_outlined,
        tone: tone,
        title: PresubmitStrings.projectAvailableBalanceTitle(
          formatTry(available),
        ),
        message: PresubmitStrings.projectAvailableBalanceMessage(
          collected: formatTry(project.collectedAmount),
          disbursed: formatTry(project.disbursedAmount),
          excessAmount: excess == null ? null : formatTry(excess),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final formState = _formKey.currentState;
    if (formState == null || !formState.validate()) return;
    final amt = MoneyInput.parse(_amountController.text).amount;
    if (amt == null || amt <= Decimal.zero) {
      SpToast.error(context, 'Geçerli bir tutar girin.');
      return;
    }

    ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    setState(() => _isSubmitting = true);

    try {
      final res = await widget.recordCapitalDisbursement(
        widget.projectId,
        milestoneName: _milestoneController.text.trim(),
        amount: amt,
        disbursementDate: _paidOn,
        recipientName: _recipientController.text.trim(),
        recipientIban: _ibanController.text.trim(),
        invoiceNumber: _invoiceController.text.trim().isNotEmpty
            ? _invoiceController.text.trim()
            : null,
      );

      if (!mounted) return;
      setState(() => _isSubmitting = false);

      if (res != null) {
        SpToast.success(
          context,
          '${formatTry(amt)} hakediş ödemesi başarıyla kaydedildi.',
        );
        Navigator.of(context).pop();
      } else {
        SpToast.error(
          context,
          'Hakediş ödemesi kaydedilemedi. Tekrar deneyin.',
        );
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      SpToast.error(
        context,
        error.message.trim().isEmpty
            ? 'Hakediş ödemesi kaydedilemedi. Tekrar deneyin.'
            : AppStrings.userErrorMessage(error),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      SpToast.error(context, 'Hakediş ödemesi kaydedilemedi. Tekrar deneyin.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.activeProject;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Müteahhit Hakediş / İlerleme Ödemesi',
                      style: TextStyle(
                        fontSize:
                            Theme.of(context).textTheme.bodyLarge?.fontSize ??
                            16,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary(context),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (project != null) ...[
                _buildProjectBalanceCard(project),
                const SizedBox(height: 10),
              ],
              testId(
                'input_disbursement_milestone',
                TextFormField(
                  textInputAction: TextInputAction.next,
                  key: const Key('input_disbursement_milestone'),
                  controller: _milestoneController,
                  decoration: InputDecoration(
                    labelText: 'Aşama / Hakediş Tanımı *',
                    hintText: 'Örn: 1. Hakediş - Malzeme Temini ve Montaj',
                    filled: true,
                    fillColor: AppColors.isDark(context)
                        ? Colors.white.withValues(alpha: 0.04)
                        : Colors.grey.shade100,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Aşama tanımı zorunludur'
                      : null,
                ),
              ),
              const SizedBox(height: 10),
              testId(
                'input_disbursement_amount',
                SpMoneyFormField(
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  key: const Key('input_disbursement_amount'),
                  controller: _amountController,
                  requiredMessage: 'Geçerli tutar girin',
                  invalidMessage: 'Geçerli tutar girin',
                  extraValidator: (amount) {
                    if (project == null) return null;
                    final available = _availableBalance(project);
                    return amount > available
                        ? CapitalProjectStrings.balanceExceeded(formatTry(available))
                        : null;
                  },
                  decoration: InputDecoration(
                    labelText: 'Ödeme Tutarı (₺) *',
                    filled: true,
                    fillColor: AppColors.isDark(context)
                        ? Colors.white.withValues(alpha: 0.04)
                        : Colors.grey.shade100,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppSpacing.sm + 2),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              testId(
                'input_disbursement_date',
                SpEffectiveDateField(
                  key: const Key('input_disbursement_date'),
                  label: 'Ödeme Tarihi',
                  value: _paidOn,
                  lastDate: _siteToday,
                  onChanged: (date) => setState(() {
                    _paidOnPicked = true;
                    _paidOn = date;
                  }),
                ),
              ),
              const SizedBox(height: 10),
              testId(
                'input_disbursement_recipient',
                TextFormField(
                  textInputAction: TextInputAction.next,
                  key: const Key('input_disbursement_recipient'),
                  controller: _recipientController,
                  decoration: InputDecoration(
                    labelText: 'Alıcı Firma / Kişi *',
                    filled: true,
                    fillColor: AppColors.isDark(context)
                        ? Colors.white.withValues(alpha: 0.04)
                        : Colors.grey.shade100,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Alıcı zorunludur'
                      : null,
                ),
              ),
              const SizedBox(height: 10),
              testId(
                'input_disbursement_iban',
                TextFormField(
                  textInputAction: TextInputAction.next,
                  key: const Key('input_disbursement_iban'),
                  controller: _ibanController,
                  decoration: InputDecoration(
                    labelText: 'Alıcı IBAN *',
                    hintText: 'TR..',
                    filled: true,
                    fillColor: AppColors.isDark(context)
                        ? Colors.white.withValues(alpha: 0.04)
                        : Colors.grey.shade100,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (v) => validateTrIban(v),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                textInputAction: TextInputAction.done,
                controller: _invoiceController,
                decoration: InputDecoration(
                  labelText: 'Fatura No (Opsiyonel)',
                  filled: true,
                  fillColor: AppColors.isDark(context)
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.grey.shade100,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: testId(
                  'btn_submit_disbursement',
                  ElevatedButton(
                    key: const Key('btn_submit_disbursement'),
                    onPressed: _isSubmitting ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.warningFill,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.control),
                      ),
                    ),
                    child: _isSubmitting
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text(
                            'Hakediş Ödemesini Kaydet',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
