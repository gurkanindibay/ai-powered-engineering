import '../../../components/site_today.dart';
import '../../../../testing/test_id.dart';

import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/capital_project_commands.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/validation/person_validators.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../components/app_fullscreen_page.dart';
import '../../../components/sp_effective_date_field.dart';

import 'package:sitepulse/ui/design_system/sp_feedback.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';

import '../../../components/tr_formats.dart';

typedef CreateCapitalProjectCallback = Future<CapitalProjectItem?> Function({
  String? siteId,
  required String title,
  String? category,
  String? description,
  required Decimal totalBudget,
  String? allocationBasis,
  DateTime? targetStartDate,
  DateTime? targetCompletionDate,
  String? contractorName,
  String? contractorTaxNo,
  String? contractorIban,
  Decimal? contractAmount,
  List<Map<String, dynamic>>? installments,
});

/// Saves an edited project; returns the error message, or null on success.
typedef UpdateCapitalProjectCallback = Future<String?> Function(
  CapitalProjectDraft draft,
  String? decisionReference,
);

/// Creates a project, or edits [existing] through [updateCapitalProject].
class CapitalProjectWizardPage extends StatefulWidget {
  final CreateCapitalProjectCallback? createCapitalProject;
  final UpdateCapitalProjectCallback? updateCapitalProject;
  final CapitalProjectItem? existing;
  final List<CapitalProjectInstallmentItem> existingInstallments;
  final int? unitCount;

  const CapitalProjectWizardPage({
    super.key,
    this.createCapitalProject,
    this.updateCapitalProject,
    this.existing,
    this.existingInstallments = const [],
    this.unitCount,
  });

  @override
  State<CapitalProjectWizardPage> createState() =>
      _CapitalProjectWizardPageState();
}

class _CapitalProjectWizardPageState extends State<CapitalProjectWizardPage> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descController = TextEditingController();
  final _budgetController = TextEditingController();
  final _contractorNameController = TextEditingController();
  final _contractorTaxController = TextEditingController();
  final _contractorIbanController = TextEditingController();

  String _selectedCategory = 'ELEVATOR';
  String _allocationBasis = 'BY_LAND_SHARE';
  int _installmentsCount = 4;
  late DateTime _firstDueDate;
  bool _isSubmitting = false;
  final _decisionController = TextEditingController();
  DateTime? _pickedStartDate;

  /// The server's date once loaded, the device date until then.
  late DateTime _today;
  bool _firstDuePicked = false;

  /// The first due date unless the manager chose a start date.
  DateTime get _startDate => _pickedStartDate ?? _firstDueDate;

  /// Due dates the manager picked, by installment number.
  final Map<int, DateTime> _dueDates = {};

  bool get _isEdit => widget.existing != null;

  List<CapitalProjectInstallmentItem> get _accrued =>
      widget.existingInstallments.where((i) => i.isAccrued).toList();

  bool get _isLocked => _accrued.isNotEmpty;

  /// Installment numbers whose due date can still be chosen.
  List<int> get _openNumbers => _isLocked
      ? widget.existingInstallments
            .where((i) => !i.isAccrued)
            .map((i) => i.installmentNumber)
            .toList()
      : List.generate(_installmentsCount, (i) => i + 1);

  DateTime _dueDate(int number) =>
      _dueDates[number] ?? _addMonths(_firstDueDate, number - 1);

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    _firstDueDate = _addMonths(_today, 1);
    _applySiteToday();
    _budgetController.addListener(_onBudgetChanged);
    final project = widget.existing;
    if (project == null) return;
    _titleController.text = project.title;
    _descController.text = project.description ?? '';
    _budgetController.text = project.totalBudget.toString().replaceAll(
      '.',
      ',',
    );
    _contractorNameController.text = project.contractorName ?? '';
    _contractorTaxController.text = project.contractorTaxNo ?? '';
    _contractorIbanController.text = project.contractorIban ?? '';
    _selectedCategory = project.category;
    _allocationBasis = project.allocationBasis;
    _pickedStartDate = project.targetStartDate;
    if (widget.existingInstallments.isNotEmpty) {
      _installmentsCount = widget.existingInstallments.length;
      for (final item in widget.existingInstallments) {
        _dueDates[item.installmentNumber] = item.dueDate;
      }
    }
  }

  Future<void> _applySiteToday() async {
    final today = await loadSiteToday();
    if (today == null || !mounted) return;
    setState(() {
      _today = today;
      if (!_isEdit && !_firstDuePicked) _firstDueDate = _addMonths(today, 1);
    });
  }

  void _onBudgetChanged() {
    if (mounted) setState(() {});
  }

  DateTime _addMonths(DateTime base, int months) {
    final targetMonthIndex = (base.year * 12) + (base.month - 1) + months;
    final year = targetMonthIndex ~/ 12;
    final month = (targetMonthIndex % 12) + 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, base.day > lastDay ? lastDay : base.day);
  }

  Future<void> _pickFirstDueDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _firstDueDate,
      firstDate: DateTime(_today.year - 1, 1, 1),
      lastDate: DateTime(_today.year + 5, 12, 31),
    );
    if (picked != null && mounted) {
      setState(() {
        _firstDuePicked = true;
        _firstDueDate = picked;
      });
    }
  }

  @override
  void dispose() {
    _budgetController.removeListener(_onBudgetChanged);
    _decisionController.dispose();
    _titleController.dispose();
    _descController.dispose();
    _budgetController.dispose();
    _contractorNameController.dispose();
    _contractorTaxController.dispose();
    _contractorIbanController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final budgetVal = MoneyInput.parse(_budgetController.text).amount;
    if (budgetVal == null || budgetVal <= Decimal.zero) {
      SpToast.error(context, 'Lütfen geçerli bir bütçe tutarı giriniz.');
      return;
    }

    setState(() => _isSubmitting = true);

    if (_isEdit) {
      await _submitEdit(budgetVal);
      return;
    }

    final installmentList = [
      for (final item in _schedule(budgetVal))
        {
          'installment_number': item.number,
          'total_installments': item.total,
          'due_date': formatEffectiveDate(item.dueDate),
          'installment_budget': item.budget.toString(),
          'percentage': item.percentage.toString(),
        },
    ];

    final created = await widget.createCapitalProject!(
      targetStartDate: _startDate,
      title: _titleController.text.trim(),
      category: _selectedCategory,
      description: _descController.text.trim().isNotEmpty
          ? _descController.text.trim()
          : null,
      totalBudget: budgetVal,
      allocationBasis: _allocationBasis,
      contractorName: _contractorNameController.text.trim().isNotEmpty
          ? _contractorNameController.text.trim()
          : null,
      contractorTaxNo: _contractorTaxController.text.trim().isNotEmpty
          ? _contractorTaxController.text.trim()
          : null,
      contractorIban: _contractorIbanController.text.trim().isNotEmpty
          ? _contractorIbanController.text.trim()
          : null,
      contractAmount: budgetVal,
      installments: installmentList,
    );

    setState(() => _isSubmitting = false);

    if (created != null && mounted) {
      SpToast.success(
        context,
        '${created.title} projesi başarıyla oluşturuldu.',
      );
      Navigator.of(context).pop();
    }
  }

  /// The schedule of [budget]: equal installments, or the stored amounts while
  /// neither the budget nor the installment count changed.
  List<CapitalProjectInstallmentDraft> _schedule(Decimal budget) {
    final count = _installmentsCount;
    final stored = widget.existingInstallments;
    final keep =
        stored.length == count && widget.existing?.totalBudget == budget;
    final each = (budget / Decimal.fromInt(count)).toDecimal(
      scaleOnInfinitePrecision: 2,
    );
    final pct = (Decimal.fromInt(100) / Decimal.fromInt(count)).toDecimal(
      scaleOnInfinitePrecision: 2,
    );
    return [
      for (var n = 1; n <= count; n++)
        CapitalProjectInstallmentDraft(
          number: n,
          total: count,
          dueDate: _dueDate(n),
          budget: keep
              ? stored[n - 1].installmentBudget
              : n == count
              ? budget - each * Decimal.fromInt(count - 1)
              : each,
          percentage: n == count
              ? Decimal.fromInt(100) - pct * Decimal.fromInt(count - 1)
              : pct,
        ),
    ];
  }

  Future<void> _submitEdit(Decimal budget) async {
    final project = widget.existing!;
    final installments = _isLocked
        ? [
            for (final item in widget.existingInstallments)
              if (!item.isAccrued)
                CapitalProjectInstallmentDraft(
                  number: item.installmentNumber,
                  total: item.totalInstallments,
                  dueDate: _dueDate(item.installmentNumber),
                  budget: item.installmentBudget,
                  percentage: item.percentage,
                ),
          ]
        : _schedule(budget);
    final decision = _decisionController.text.trim();
    final error = await widget.updateCapitalProject!(
      CapitalProjectDraft(
        siteId: project.siteId,
        title: _titleController.text.trim(),
        category: _selectedCategory,
        description: _descController.text.trim(),
        totalBudget: budget,
        allocationBasis: _allocationBasis,
        targetStartDate: _startDate,
        contractorName: _contractorNameController.text.trim(),
        contractorTaxNo: _contractorTaxController.text.trim(),
        contractorIban: _contractorIbanController.text.trim(),
        installments: installments,
      ),
      decision.isEmpty ? null : decision,
    );
    if (!mounted) return;
    setState(() => _isSubmitting = false);
    if (error != null) {
      SpToast.error(context, error);
      return;
    }
    SpToast.success(context, 'Proje güncellendi.');
    Navigator.of(context).pop();
  }

  Widget _buildDates(BuildContext context) {
    final latest = DateTime(_today.year + 10);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        testId(
          'input_capital_project_start_date',
          SpEffectiveDateField(
            key: const Key('input_capital_project_start_date'),
            label: 'Başlangıç Tarihi',
            value: _startDate,
            lastDate: latest,
            onChanged: (date) => setState(() => _pickedStartDate = date),
          ),
        ),
        // A new project picks its first due date with the button above.
        for (final number in _openNumbers.where((n) => _isEdit || n > 1)) ...[
          const SizedBox(height: AppSpacing.sm),
          testId(
            'input_installment_due_date_$number',
            SpEffectiveDateField(
              key: Key('input_installment_due_date_$number'),
              label: '$number. Taksit Vadesi',
              value: _dueDate(number),
              lastDate: latest,
              onChanged: (date) => setState(() => _dueDates[number] = date),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppFullscreenPage(
      title: _isEdit ? 'Demirbaş Projesini Düzenle' : 'Yeni Demirbaş Projesi',
      subtitle: 'KMK 20/b Uyumlu Demirbaş ve Yatırım Planı Tanımlayın',
      icon: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.accentCyan.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(
          Icons.handyman_rounded,
          color: AppColors.accentCyan,
          size: 20,
        ),
      ),
      // Sticky, so the button stays reachable below the due date fields.
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          SizedBox(
            height: 48,
            child: testId(
              'btn_submit_capital_project',
              ElevatedButton(
                key: const Key('btn_submit_capital_project'),
                onPressed: _isSubmitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryFill,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                  ),
                  elevation: 0,
                ),
                child: _isSubmitting
                    ? const CircularProgressIndicator(color: Colors.white)
                    : Text(
                        _isEdit
                            ? 'Değişiklikleri Kaydet'
                            : 'Demirbaş Projesini ve Taksit Planını Başlat',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Proje Başlığı
            testId(
              'input_capital_project_title',
              TextFormField(
                textInputAction: TextInputAction.next,
                key: const Key('input_capital_project_title'),
                controller: _titleController,
                decoration: InputDecoration(
                  labelText: 'Proje Başlığı *',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  hintText: 'Örn: Asansör Revizyonu ve Yeşil Etiketleme',
                  filled: true,
                  fillColor: AppColors.isDark(context)
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.grey.shade100,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Başlık zorunludur'
                    : null,
              ),
            ),
            const SizedBox(height: 16),

            // Kategori
            Text(
              'Demirbaş Kategorisi',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 6),
            testId(
              'dropdown_capital_project_category',
              DropdownButtonFormField<String>(
                key: const Key('dropdown_capital_project_category'),
                value: _selectedCategory,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppColors.isDark(context)
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.grey.shade100,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'ELEVATOR',
                    child: Text('Asansör & Revizyon'),
                  ),
                  DropdownMenuItem(
                    value: 'ROOF_FACADE',
                    child: Text('Çatı & Dış Cephe Yalıtımı'),
                  ),
                  DropdownMenuItem(
                    value: 'BOILER_HEATING',
                    child: Text('Merkezi Kazan & Isıtma'),
                  ),
                  DropdownMenuItem(
                    value: 'SECURITY_SYSTEM',
                    child: Text('Kamera & Güvenlik'),
                  ),
                  DropdownMenuItem(
                    value: 'LANDSCAPING',
                    child: Text('Çevre Düzeni & Peyzaj'),
                  ),
                  DropdownMenuItem(
                    value: 'GENERATOR',
                    child: Text('Jeneratör & Enerji'),
                  ),
                  DropdownMenuItem(
                    value: 'OTHER',
                    child: Text('Diğer Demirbaş'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _selectedCategory = val);
                },
              ),
            ),
            const SizedBox(height: 16),

            // Toplam Bütçe
            testId(
              'input_capital_project_budget',
              SpMoneyFormField(
                key: const Key('input_capital_project_budget'),
                controller: _budgetController,
                requiredMessage: 'Bütçe zorunludur',
                invalidMessage: 'Geçerli bir tutar girin',
                decoration: InputDecoration(
                  labelText: 'Toplam Proje Bütçesi (₺) *',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  hintText: 'Örn: 120.000,00',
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
            const SizedBox(height: 16),

            // Paylaşım Esası
            Text(
              'Paylaşım Esası (KMK Standartları)',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 6),
            testId(
              'radio_allocation_by_land_share',
              RadioListTile<String>(
                title: const Text(
                  'Arsa Payı Oranında (KMK Madde 20/b - Yasal Standart)',
                ),
                subtitle: const Text(
                  'Her bağımsız bölüm tapudaki arsa payı nispetinde borçlandırılır.',
                ),
                value: 'BY_LAND_SHARE',
                groupValue: _allocationBasis,
                activeColor: AppColors.accentCyan,
                onChanged: _isLocked
                    ? null
                    : (v) => setState(() => _allocationBasis = v!),
              ),
            ),
            testId(
              'radio_allocation_equal',
              RadioListTile<String>(
                title: const Text('Bağımsız Bölüm Başına Eşit'),
                subtitle: const Text(
                  'Bütçe tüm dairelere eşit olarak bölünür.',
                ),
                value: 'EQUAL_PER_UNIT',
                groupValue: _allocationBasis,
                activeColor: AppColors.accentCyan,
                onChanged: _isLocked
                    ? null
                    : (v) => setState(() => _allocationBasis = v!),
              ),
            ),
            const SizedBox(height: 16),

            if (!_isLocked) ...[
              // Taksit Sayısı
              Text(
                'Taksit Sayısı',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [1, 2, 3, 4, 6, 12].map((cnt) {
                    final isSelected = _installmentsCount == cnt;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8.0),
                      child: testId(
                        'chip_installments_$cnt',
                        InkWell(
                          onTap: () => setState(() => _installmentsCount = cnt),
                          borderRadius: BorderRadius.circular(AppRadius.chip),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: AppSpacing.sm,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.accentCyan
                                  : Colors.grey.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(
                                AppRadius.chip,
                              ),
                            ),
                            child: Text(
                              '$cnt Taksit',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: isSelected
                                    ? Colors.white
                                    : AppColors.textPrimary(context),
                                fontSize: Theme.of(context)
                                    .textTheme
                                    .bodySmall!
                                    .fontSize,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (!_isEdit) ...[
              // First due date
              Text(
                'İlk Taksit Son Ödeme Tarihi',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary(context),
                ),
              ),
              const SizedBox(height: 6),
              testId(
                'btn_pick_first_due_date',
                OutlinedButton.icon(
                  key: const Key('btn_pick_first_due_date'),
                  onPressed: _pickFirstDueDate,
                  icon: const Icon(Icons.calendar_today, size: 16),
                  label: Text(trDay(_firstDueDate.toIso8601String())),
                ),
              ),
              const SizedBox(height: 12),

              // Live per-flat split preview
              _buildSplitPreviewCard(context),
              const SizedBox(height: 16),
            ],
            _buildDates(context),
            const SizedBox(height: 16),
            if (_isLocked) ...[
              testId(
                'input_capital_decision_reference',
                TextFormField(
                  key: const Key('input_capital_decision_reference'),
                  controller: _decisionController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText:
                        'Karar Numarası (bütçe değişikliği için zorunlu)',
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Müteahhit Bilgileri
            Text(
              'Yüklenici / Müteahhit Bilgileri (Opsiyonel)',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary(context),
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              textInputAction: TextInputAction.next,
              controller: _contractorNameController,
              decoration: InputDecoration(
                labelText: 'Müteahhit Firma Unvanı',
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
            const SizedBox(height: 8),
            TextFormField(
              textInputAction: TextInputAction.next,
              controller: _contractorIbanController,
              decoration: InputDecoration(
                labelText: 'Müteahhit IBAN',
                filled: true,
                fillColor: AppColors.isDark(context)
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.grey.shade100,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
              validator: (value) => validateTrIban(value, required: false),
            ),
            const SizedBox(height: 16),

            // Açıklama
            TextFormField(
              textInputAction: TextInputAction.newline,
              controller: _descController,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Açıklama / Karar Defteri Maddesi',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                hintText: 'Örn: 2026/04 sayılı Olağanüstü Genel Kurul Kararı gereğince başlatılmıştır.',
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
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildSplitPreviewCard(BuildContext context) {
    final budget = MoneyInput.parse(_budgetController.text).amount;
    if (budget == null || budget <= Decimal.zero) {
      return const SizedBox.shrink();
    }
    final perInstallment = (budget / Decimal.fromInt(_installmentsCount))
        .toDecimal(scaleOnInfinitePrecision: 2);
    final units = widget.unitCount;
    final hasUnits = units != null && units > 0;
    final perUnitTotal = hasUnits
        ? (budget / Decimal.fromInt(units)).toDecimal(
            scaleOnInfinitePrecision: 2,
          )
        : null;
    final perUnitInstallment = hasUnits
        ? (perInstallment / Decimal.fromInt(units)).toDecimal(
            scaleOnInfinitePrecision: 2,
          )
        : null;
    final lastDueDate = _dueDate(_installmentsCount);

    return testId(
      'capital_project_split_preview',
      Container(
        key: const Key('capital_project_split_preview'),
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.accentCyan.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(
            color: AppColors.accentCyan.withValues(alpha: 0.25),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Önizleme ($_installmentsCount Taksit)',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.primaryText(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Taksit tutarı: ${formatTry(perInstallment)} • Tarihler: ${trDay(_firstDueDate.toIso8601String())} – ${trDay(lastDueDate.toIso8601String())}',
              style: TextStyle(
                fontSize: Theme.of(context).textTheme.bodySmall?.fontSize ?? 12,
                color: AppColors.textPrimary(context),
              ),
            ),
            if (hasUnits &&
                perUnitTotal != null &&
                perUnitInstallment != null) ...[
              const SizedBox(height: 4),
              Text(
                _allocationBasis == 'BY_LAND_SHARE'
                    ? 'Daire başı ortalama ($units daire): ${formatTry(perUnitTotal)} toplam (${formatTry(perUnitInstallment)} / taksit) — kesin tutar arsa payına göre hesaplanır.'
                    : 'Daire başı eşit pay ($units daire): ${formatTry(perUnitTotal)} toplam (${formatTry(perUnitInstallment)} / taksit).',
                style: TextStyle(
                  fontSize:
                      Theme.of(context).textTheme.bodySmall?.fontSize ?? 12,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Record Contractor Disbursement Modal
// ---------------------------------------------------------------------------
