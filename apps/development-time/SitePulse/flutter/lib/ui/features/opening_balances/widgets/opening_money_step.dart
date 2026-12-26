import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';

import '../../../../testing/test_id.dart';
import '../view_models/opening_balances_controller.dart';
import 'opening_labels.dart';
import 'opening_late_debt_hint.dart';

/// Step 1: the opening date and the first fiscal year it gives (OB-1, OB-2).
class OpeningDateStep extends StatelessWidget {
  const OpeningDateStep({super.key, required this.controller});

  final OpeningBalancesController controller;

  Future<void> _pick(BuildContext context) async {
    final choice = await showSpSelection<DateTime>(
      context: context,
      title: 'Açılış tarihi',
      options: openingDateOptions(controller.today),
      labelOf: dayTitle,
      selected: controller.openingDate,
      idOf: (date) => 'opening_date_option_${apiDate(date)}',
    );
    if (choice != null) controller.setDate(choice);
  }

  @override
  Widget build(BuildContext context) {
    final date = controller.openingDate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'SitePulse\'un aidat tahakkuk edeceği ilk ayın birinci günü. Tüm '
          'bakiyeler bir önceki günün sonu itibarıyla girilir.',
        ),
        const SizedBox(height: AppSpacing.md),
        testId(
          'opening_date',
          OutlinedButton.icon(
            key: const Key('opening_date'),
            icon: const Icon(Icons.event_outlined),
            label: Text(date == null ? 'Tarih seçin' : dayTitle(date)),
            onPressed: () => _pick(context),
          ),
        ),
        if (date != null) ...[
          const SizedBox(height: AppSpacing.md),
          testId(
            'opening_first_year',
            Text(
              firstYearText(date, controller.data!.fiscalYearStartMonth),
              key: const Key('opening_first_year'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ],
        OpeningLateDebtHint(controller: controller),
      ],
    );
  }
}

/// Step 2: cash, bank, reserve fund and unpaid vendor bills (OB-5).
class OpeningMoneyStep extends StatefulWidget {
  const OpeningMoneyStep({
    super.key,
    required this.formKey,
    required this.controller,
  });

  final GlobalKey<FormState> formKey;
  final OpeningBalancesController controller;

  @override
  State<OpeningMoneyStep> createState() => _OpeningMoneyStepState();
}

class _OpeningMoneyStepState extends State<OpeningMoneyStep> {
  late final _cash = _field(widget.controller.cash);
  late final _bank = _field(widget.controller.bank);
  late final _reserve = _field(widget.controller.reserve);
  late final _vendors = _field(widget.controller.vendorPayables);

  static TextEditingController _field(Decimal amount) => TextEditingController(
    text: amount == Decimal.zero ? '' : amountText(amount),
  );

  @override
  void dispose() {
    _cash.dispose();
    _bank.dispose();
    _reserve.dispose();
    _vendors.dispose();
    super.dispose();
  }

  Widget _money(
    String id,
    String label,
    TextEditingController text,
    ValueChanged<Decimal> onChanged, {
    String? Function(Decimal)? extra,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: testId(
      id,
      SpMoneyFormField(
        key: Key(id),
        controller: text,
        required: false,
        positive: false,
        restrictInput: true,
        extraValidator: (amount) => amount < Decimal.zero
            ? 'Tutar negatif olamaz'
            : extra?.call(amount),
        decoration: InputDecoration(labelText: label),
        onAmountChanged: (amount) => onChanged(amount ?? Decimal.zero),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Form(
      key: widget.formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Boş bırakılan alan 0 kabul edilir.'),
          const SizedBox(height: AppSpacing.md),
          _money('opening_cash', 'Kasa', _cash, (v) => c.cash = v),
          _money('opening_bank', 'Banka', _bank, (v) => c.bank = v),
          _money(
            'opening_reserve',
            'Yedek akçe (kasa ve bankanın içinde)',
            _reserve,
            (v) => c.reserve = v,
            extra: (amount) => amount > c.cash + c.bank
                ? 'Yedek akçe kasa ve banka toplamını aşamaz'
                : null,
          ),
          _money(
            'opening_vendors',
            'Ödenmemiş tedarikçi faturaları (toplam)',
            _vendors,
            (v) => c.vendorPayables = v,
          ),
        ],
      ),
    );
  }
}
