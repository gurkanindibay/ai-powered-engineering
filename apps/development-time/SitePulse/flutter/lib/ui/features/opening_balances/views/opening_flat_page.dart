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
import '../widgets/opening_labels.dart';

/// The month choice for a debt whose months are not known (Q5).
const _earlier = 'EARLIER';

/// One flat's debts (month by month, or one "earlier debt" line) and credit.
/// Pops with the flat's lines.
class OpeningFlatPage extends StatefulWidget {
  const OpeningFlatPage({
    super.key,
    required this.unit,
    required this.lines,
    required this.openingDate,
  });

  final OpeningUnit unit;
  final List<OpeningLine> lines;
  final DateTime openingDate;

  @override
  State<OpeningFlatPage> createState() => _OpeningFlatPageState();
}

class _OpeningFlatPageState extends State<OpeningFlatPage> {
  final _form = GlobalKey<FormState>();
  final _principal = TextEditingController();
  final _lateFee = TextEditingController();
  final _note = TextEditingController();
  late final List<OpeningLine> _lines = List.of(widget.lines);
  OpeningDebtor _debtor = OpeningDebtor.owner;
  OpeningLineKind _kind = OpeningLineKind.debt;
  String? _month;
  DateTime? _due;

  bool get _isDebt => _kind == OpeningLineKind.debt;

  @override
  void dispose() {
    _principal.dispose();
    _lateFee.dispose();
    _note.dispose();
    super.dispose();
  }

  /// The months before the opening date, newest first.
  List<String> get _monthOptions => [
    for (var back = 1; back <= 60; back++)
      apiDate(
        DateTime(widget.openingDate.year, widget.openingDate.month - back, 1),
      ).substring(0, 7),
    _earlier,
  ];

  String _monthLabel(String key) =>
      key == _earlier ? 'Daha eski borç (tek satır)' : monthKeyTitle(key);

  Future<void> _pickMonth() async {
    final choice = await showSpSelection<String>(
      context: context,
      title: 'Borcun ayı',
      options: _monthOptions,
      labelOf: _monthLabel,
      selected: _month,
      idOf: (key) => 'opening_month_option_$key',
    );
    if (choice == null || !mounted) return;
    setState(() {
      _month = choice;
      // The 10th of the month, kept before the opening date, until changed.
      final tenth = DateTime.tryParse('$choice-10');
      if (tenth != null) {
        _due = tenth.isBefore(widget.openingDate)
            ? tenth
            : widget.openingDate.subtract(const Duration(days: 1));
      }
    });
  }

  Future<void> _pickDue() async {
    final last = widget.openingDate.subtract(const Duration(days: 1));
    final picked = await showDatePicker(
      context: context,
      initialDate: _due ?? last,
      firstDate: DateTime(widget.openingDate.year - 20),
      lastDate: last,
    );
    if (picked != null && mounted) setState(() => _due = picked);
  }

  /// Adds the entered line; false when something is missing.
  bool _add() {
    if (!(_form.currentState?.validate() ?? false)) return false;
    final principal = MoneyInput.parse(_principal.text).amount ?? Decimal.zero;
    final lateFee = _isDebt
        ? MoneyInput.parse(_lateFee.text).amount ?? Decimal.zero
        : Decimal.zero;
    String? refusal;
    if (principal + lateFee <= Decimal.zero) {
      refusal = 'Tutar sıfırdan büyük olmalıdır.';
    } else if (_isDebt && (_month == null || _due == null)) {
      refusal = 'Borç için ayı ve vade tarihini seçin.';
    } else if (_lines.any(
      (line) => line.debtor == _debtor && line.kind != _kind,
    )) {
      refusal = 'Aynı borçlu için hem borç hem alacak girilemez.';
    }
    if (refusal != null) {
      SpToast.warning(context, refusal);
      return false;
    }
    final note = _note.text.trim();
    setState(() {
      _lines.add(
        OpeningLine(
          unitId: widget.unit.unitId,
          debtor: _debtor,
          kind: _kind,
          periodKey: !_isDebt
              ? null
              : _month == _earlier
              ? apiDate(_due!).substring(0, 7)
              : _month,
          dueDate: _isDebt ? _due : null,
          principal: principal,
          lateFee: lateFee,
          note: note.isEmpty ? null : note,
        ),
      );
      _principal.clear();
      _lateFee.clear();
      _note.clear();
      _month = null;
      _due = null;
    });
    return true;
  }

  void _done() {
    // An amount typed but not added would otherwise be lost silently.
    if (_principal.text.trim().isNotEmpty && !_add()) return;
    Navigator.pop(context, _lines);
  }

  Widget _chip(String id, String label, bool selected, VoidCallback onTap) =>
      SpFilterChip(
        id: id,
        label: label,
        selected: selected,
        onSelected: () => setState(onTap),
      );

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

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: openingUnitLabel(widget.unit),
    bottomBar: testId(
      'opening_flat_done',
      FilledButton(
        key: const Key('opening_flat_done'),
        onPressed: _done,
        child: const Text('Tamam'),
      ),
    ),
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, line) in _lines.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(formatTry(line.total)),
              subtitle: Text(openingLineTitle(line)),
              trailing: testId(
                'opening_line_remove_$index',
                IconButton(
                  key: Key('opening_line_remove_$index'),
                  tooltip: 'Satırı sil',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => _lines.removeAt(index)),
                ),
              ),
            ),
          if (_lines.isNotEmpty) const Divider(height: AppSpacing.xl),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final kind in OpeningLineKind.values)
                _chip(
                  'opening_kind_${kind.code}',
                  kind.label,
                  _kind == kind,
                  () => _kind = kind,
                ),
              if (widget.unit.hasTenant)
                for (final debtor in OpeningDebtor.values)
                  _chip(
                    'opening_debtor_${debtor.code}',
                    debtor.label,
                    _debtor == debtor,
                    () => _debtor = debtor,
                  ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (_isDebt) ...[
            _picker(
              'opening_month',
              Icons.calendar_month_outlined,
              _month == null ? 'Borcun ayını seçin' : _monthLabel(_month!),
              _pickMonth,
            ),
            const SizedBox(height: AppSpacing.sm),
            _picker(
              'opening_due',
              Icons.event_outlined,
              _due == null ? 'Vade tarihi seçin' : 'Vade ${screenDate(_due!)}',
              _pickDue,
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          testId(
            'opening_principal',
            SpMoneyFormField(
              key: const Key('opening_principal'),
              controller: _principal,
              required: false,
              positive: false,
              restrictInput: true,
              decoration: InputDecoration(
                labelText: _isDebt ? 'Kalan anapara' : 'Alacak tutarı',
              ),
            ),
          ),
          if (_isDebt) ...[
            const SizedBox(height: AppSpacing.md),
            testId(
              'opening_late_fee',
              SpMoneyFormField(
                key: const Key('opening_late_fee'),
                controller: _lateFee,
                required: false,
                positive: false,
                restrictInput: true,
                decoration: const InputDecoration(
                  labelText: 'Açılışa kadar işlemiş gecikme tazminatı',
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          testId(
            'opening_note',
            TextFormField(
              key: const Key('opening_note'),
              controller: _note,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Not (isteğe bağlı)',
              ),
            ),
          ),
          _picker('opening_line_add', Icons.add, 'Satır ekle', _add),
        ],
      ),
    ),
  );
}
