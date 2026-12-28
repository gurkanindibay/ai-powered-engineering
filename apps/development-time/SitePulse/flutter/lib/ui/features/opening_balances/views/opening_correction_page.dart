import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse/ui/design_system/sp_filter_chip.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';

import '../../../../testing/test_id.dart';
import '../view_models/opening_balances_controller.dart';
import '../widgets/opening_labels.dart';

/// What can be corrected: a money total, a recorded debt or credit, or a
/// missed one.
typedef _Choice = ({String id, OpeningTarget target, OpeningLine? line});

/// Adds one correction to confirmed opening balances (OB-12). Nothing recorded
/// is edited; the old figure is reversed and the new one posted.
class OpeningCorrectionPage extends StatefulWidget {
  const OpeningCorrectionPage({super.key, required this.controller});

  final OpeningBalancesController controller;

  @override
  State<OpeningCorrectionPage> createState() => _OpeningCorrectionPageState();
}

class _OpeningCorrectionPageState extends State<OpeningCorrectionPage> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _lateFee = TextEditingController();
  final _reason = TextEditingController();
  _Choice? _choice;
  OpeningUnit? _unit;
  OpeningDebtor _debtor = OpeningDebtor.owner;
  DateTime? _due;

  /// Original month `yyyy-MM` of a missed debt; it may differ from the due date's.
  String? _month;
  bool _sending = false;

  OpeningBalancesController get _controller => widget.controller;
  OpeningDraft get _current => _controller.data!.draft!;
  bool get _isDebt => _choice?.target == OpeningTarget.debt;

  /// A missed debt or a flat credit still needs its flat.
  bool get _needsFlat =>
      _choice != null &&
      _choice!.line == null &&
      (_isDebt || _choice!.target == OpeningTarget.credit);

  @override
  void dispose() {
    _amount.dispose();
    _lateFee.dispose();
    _reason.dispose();
    super.dispose();
  }

  List<_Choice> get _choices => [
    for (final target in OpeningTarget.values)
      if (target != OpeningTarget.debt && target != OpeningTarget.credit)
        (id: target.code, target: target, line: null),
    for (final (index, line) in _current.lines.indexed)
      (
        id: 'line_$index',
        target: line.isDebt ? OpeningTarget.debt : OpeningTarget.credit,
        line: line,
      ),
    (id: 'new_debt', target: OpeningTarget.debt, line: null),
    (id: 'new_credit', target: OpeningTarget.credit, line: null),
  ];

  Decimal _money(OpeningTarget target) => switch (target) {
    OpeningTarget.cash => _current.cash,
    OpeningTarget.bank => _current.bank,
    OpeningTarget.reserve => _current.reserve,
    OpeningTarget.vendorPayables => _current.vendorPayables,
    _ => Decimal.zero,
  };

  String _flatLabel(String unitId) => [
    for (final unit in _controller.units)
      if (unit.unitId == unitId) openingUnitLabel(unit),
  ].join();

  String _label(_Choice choice) {
    final line = choice.line;
    if (line != null) {
      return '${_flatLabel(line.unitId)} · ${openingLineTitle(line)} · '
          '${formatTry(line.total)}';
    }
    return switch (choice.id) {
      'new_debt' => 'Unutulan devir borcu ekle',
      'new_credit' => 'Daire alacağı ekle veya değiştir',
      _ => '${choice.target.label} · ${formatTry(_money(choice.target))}',
    };
  }

  Future<void> _pickTarget() async {
    final choices = _choices;
    final picked = await showSpSelection<_Choice>(
      context: context,
      title: 'Neyi düzelteceksiniz?',
      options: choices,
      labelOf: _label,
      idOf: (choice) => 'opening_target_${choice.id}',
      searchable: true,
    );
    if (picked == null || !mounted) return;
    final line = picked.line;
    setState(() {
      _choice = picked;
      _unit = null;
      _due = null;
      _month = null;
      _debtor = line?.debtor ?? OpeningDebtor.owner;
      _amount.text = line != null
          ? amountText(line.principal)
          : picked.id.startsWith('new_')
          ? ''
          : amountText(_money(picked.target));
      _lateFee.text = line != null && line.isDebt
          ? amountText(line.lateFee)
          : '';
    });
  }

  Future<void> _pickUnit() async {
    final picked = await showSpSelection<OpeningUnit>(
      context: context,
      title: 'Daire',
      options: _controller.units,
      labelOf: openingUnitLabel,
      idOf: (unit) => 'opening_correction_unit_${unit.unitId}',
      searchable: true,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _unit = picked;
      if (!picked.hasTenant) _debtor = OpeningDebtor.owner;
    });
  }

  Future<void> _pickMonth() async {
    final opening = _current.openingDate;
    final picked = await showSpSelection<String>(
      context: context,
      title: 'Borcun ayı',
      options: [
        for (var back = 1; back <= 60; back++)
          apiDate(DateTime(opening.year, opening.month - back, 1))
              .substring(0, 7),
      ],
      labelOf: monthKeyTitle,
      selected: _month,
      idOf: (key) => 'opening_correction_month_$key',
    );
    if (picked != null && mounted) setState(() => _month = picked);
  }

  Future<void> _pickDue() async {
    final last = _current.openingDate.subtract(const Duration(days: 1));
    final picked = await showDatePicker(
      context: context,
      initialDate: _due ?? last,
      firstDate: DateTime(_current.openingDate.year - 20),
      lastDate: last,
    );
    if (picked != null && mounted) setState(() => _due = picked);
  }

  Future<void> _submit() async {
    final choice = _choice;
    if (choice == null) {
      SpToast.warning(context, 'Neyi düzelteceğinizi seçin.');
      return;
    }
    if (!(_form.currentState?.validate() ?? false)) return;
    final newDebt = _isDebt && choice.line == null;
    if (_needsFlat && _unit == null) {
      SpToast.warning(context, 'Daireyi seçin.');
      return;
    }
    if (newDebt && (_month == null || _due == null)) {
      SpToast.warning(context, 'Borcun ayını ve vade tarihini seçin.');
      return;
    }
    final reason = _reason.text.trim();
    if (reason.length < 5) {
      SpToast.warning(context, 'Gerekçe en az 5 karakter olmalıdır.');
      return;
    }
    final line = choice.line;
    final oldTotal = line != null
        ? line.total
        : choice.id.startsWith('new_')
        ? Decimal.zero
        : _money(choice.target);
    final newTotal =
        (MoneyInput.parse(_amount.text).amount ?? Decimal.zero) +
        (_isDebt
            ? MoneyInput.parse(_lateFee.text).amount ?? Decimal.zero
            : Decimal.zero);
    final accepted = await AppFullscreenPage.pushConfirmation(
      context: context,
      title: 'Düzeltme kaydedilsin mi?',
      message:
          '${formatTry(oldTotal)} → ${formatTry(newTotal)}\n'
          'Eski kayıt silinmez; iptal satırı ve yeni satır eklenir. '
          'Düzeltme de geri alınamaz, yalnızca yeni bir düzeltme eklenebilir.',
      confirmId: 'opening_correction_accept',
      cancelId: 'opening_correction_cancel',
    );
    if (accepted != true || !mounted) return;
    setState(() => _sending = true);
    final ok = await _controller.correct(
      OpeningCorrectionRequest(
        target: choice.target,
        unitId: choice.line?.unitId ?? _unit?.unitId,
        debtor: _isDebt || choice.target == OpeningTarget.credit
            ? _debtor
            : null,
        dueId: choice.line?.dueId,
        periodKey: newDebt ? _month : null,
        dueDate: newDebt ? _due : null,
        amount: MoneyInput.parse(_amount.text).amount ?? Decimal.zero,
        lateFee: _isDebt
            ? MoneyInput.parse(_lateFee.text).amount ?? Decimal.zero
            : Decimal.zero,
        reason: reason,
      ),
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (!ok) {
      SpToast.error(context, _controller.error ?? '');
      return;
    }
    SpToast.success(context, 'Düzeltme kaydedildi.');
    Navigator.pop(context);
  }

  Widget _picker(
    String id,
    IconData icon,
    String label,
    VoidCallback onPressed,
  ) => testId(
    id,
    OutlinedButton.icon(
      key: Key(id),
      icon: Icon(icon),
      label: Text(label),
      onPressed: onPressed,
    ),
  );

  String? _validateAmount(Decimal amount) => switch (_choice?.target) {
    OpeningTarget.reserve when amount > _current.cash + _current.bank =>
      'Yedek akçe kasa ve banka toplamını aşamaz',
    OpeningTarget.cash when amount + _current.bank < _current.reserve =>
      'Yedek akçe kasa ve banka toplamını aşamaz',
    OpeningTarget.bank when _current.cash + amount < _current.reserve =>
      'Yedek akçe kasa ve banka toplamını aşamaz',
    _ => null,
  };

  Widget _amountField(
    String id,
    TextEditingController controller,
    String label, {
    bool required = true,
    String? Function(Decimal)? extraValidator,
  }) => testId(
    id,
    SpMoneyFormField(
      key: Key(id),
      controller: controller,
      required: required,
      positive: false,
      restrictInput: true,
      extraValidator: extraValidator,
      decoration: InputDecoration(labelText: label),
    ),
  );

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Düzeltme ekle',
    bottomBar: testId(
      'opening_correction_save',
      FilledButton(
        key: const Key('opening_correction_save'),
        onPressed: _sending ? null : _submit,
        child: const Text('Kaydet'),
      ),
    ),
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _picker(
            'opening_correction_target',
            Icons.tune_outlined,
            _choice == null ? 'Neyi düzelteceksiniz?' : _label(_choice!),
            _pickTarget,
          ),
          if (_needsFlat) ...[
            const SizedBox(height: AppSpacing.sm),
            _picker(
              'opening_correction_flat',
              Icons.door_front_door_outlined,
              _unit == null ? 'Daire seçin' : openingUnitLabel(_unit!),
              _pickUnit,
            ),
            if (_unit?.hasTenant ?? false) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final debtor in OpeningDebtor.values)
                    SpFilterChip(
                      id: 'opening_correction_debtor_${debtor.code}',
                      label: debtor.label,
                      selected: _debtor == debtor,
                      onSelected: () => setState(() => _debtor = debtor),
                    ),
                ],
              ),
            ],
            if (_isDebt) ...[
              const SizedBox(height: AppSpacing.sm),
              _picker(
                'opening_correction_month',
                Icons.calendar_month_outlined,
                _month == null ? 'Borcun ayını seçin' : monthKeyTitle(_month!),
                _pickMonth,
              ),
              const SizedBox(height: AppSpacing.sm),
              _picker(
                'opening_correction_due',
                Icons.event_outlined,
                _due == null
                    ? 'Vade tarihi seçin'
                    : 'Vade ${screenDate(_due!)}',
                _pickDue,
              ),
            ],
          ],
          if (_choice != null) ...[
            const SizedBox(height: AppSpacing.md),
            _amountField(
              'opening_correction_amount',
              _amount,
              _isDebt ? 'Doğru kalan anapara' : 'Doğru tutar',
              extraValidator: _validateAmount,
            ),
            if (_isDebt) ...[
              const SizedBox(height: AppSpacing.md),
              _amountField(
                'opening_correction_late_fee',
                _lateFee,
                'Açılışa kadar işlemiş gecikme tazminatı',
                required: false,
              ),
            ],
          ],
          const SizedBox(height: AppSpacing.md),
          testId(
            'opening_correction_reason',
            TextFormField(
              key: const Key('opening_correction_reason'),
              controller: _reason,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'Gerekçe'),
            ),
          ),
        ],
      ),
    ),
  );
}
