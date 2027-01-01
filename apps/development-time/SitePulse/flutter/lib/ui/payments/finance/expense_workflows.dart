import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../navigation/sub_view.dart';
import '../../components/read_only_settings.dart';

import 'package:sitepulse_domain/domain/validation/person_validators.dart'
    show validateTaxId;

import 'finance_workflow.dart';

class ExpenseWorkflowActions extends StatelessWidget {
  const ExpenseWorkflowActions({
    super.key,
    required this.repository,
    required this.canManage,
    required this.refreshExpenses,
  });

  final PaymentsPhase3Repository repository;
  final bool canManage;
  final VoidCallback refreshExpenses;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    children: [
      SubViewPage(
        path: 'vendors',
        open: () => openFinancePage<void>(context, 'Tedarikçiler', _vendors()),
        builder: (_, trigger) => FinanceActionButton(
          id: 'finance_vendors',
          label: 'Tedarikçiler',
          onPressed: trigger,
        ),
      ),
      if (canManage)
        FinanceActionButton(
          id: 'finance_new_expense',
          label: 'Yeni gider faturası',
          onPressed: () async {
            final saved = await openFinancePage<bool>(
              context,
              'Yeni gider faturası',
              FinanceDataPanel(
                load: repository.vendors,
                builder: (context, rows, reload) {
                  final active = rows.where((vendor) => vendor.active).toList();
                  if (active.isEmpty) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Fatura kaydetmek için önce bir tedarikçi ekleyin.',
                        ),
                        FinanceActionButton(
                          id: 'finance_expense_add_vendor',
                          label: 'Tedarikçi ekle',
                          onPressed: () async {
                            await openFinancePage<void>(
                              context,
                              'Tedarikçiler',
                              _vendors(),
                            );
                            reload();
                          },
                        ),
                      ],
                    );
                  }
                  return _ExpenseForm(repository: repository, vendors: active);
                },
              ),
            );
            if (saved == true && context.mounted) refreshExpenses();
          },
        ),
      SubViewPage(
        path: 'invoice-limit',
        open: () => openFinancePage<void>(
          context,
          'Fatura onay limiti',
          FinanceDataPanel(
            load: repository.expenseApprovalLimit,
            builder: (_, limit, __) => canManage
                ? _ApprovalLimitForm(repository: repository, limit: limit)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const ReadOnlyBadge(),
                      const SizedBox(height: 8),
                      const Text(
                        'Yönetim onayı gerektiren fatura tutarı sınırı (bu tutarın üzeri onaya gider)',
                      ),
                      const SizedBox(height: 8),
                      ReadOnlyFigureRow(
                        label: 'Fatura onay limiti',
                        value: formatTry(limit),
                      ),
                    ],
                  ),
          ),
        ),
        builder: (_, trigger) => FinanceActionButton(
          id: 'finance_expense_policy',
          label: 'Fatura onay limiti',
          onPressed: trigger,
        ),
      ),
    ],
  );

  Widget _vendors() => FinanceDataPanel(
    load: repository.vendors,
    builder: (context, rows, reload) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!canManage) ...[const ReadOnlyBadge(), const SizedBox(height: 8)],
        if (canManage)
          FinanceActionButton(
            id: 'finance_new_vendor',
            label: 'Yeni tedarikçi',
            onPressed: () async {
              final saved = await openFinancePage<bool>(
                context,
                'Yeni tedarikçi',
                _VendorForm(repository: repository),
              );
              if (saved == true && context.mounted) reload();
            },
          ),
        if (rows.isEmpty)
          Text(
            canManage ? 'Tedarikçi yok.' : 'Tedarikçi yok. $managerAddsRecords',
          ),
        for (final vendor in rows)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(vendor.name),
            subtitle: Text(
              [
                vendor.taxId,
                if (vendor.iban case final iban?) iban,
                if (vendor.email case final email?) email,
                if (vendor.phone case final phone?) phone,
                if (!vendor.active) 'Pasif',
              ].join(' · '),
            ),
          ),
      ],
    ),
  );
}

class _VendorForm extends StatefulWidget {
  const _VendorForm({required this.repository});
  final PaymentsPhase3Repository repository;

  @override
  State<_VendorForm> createState() => _VendorFormState();
}

class _VendorFormState extends State<_VendorForm> {
  final _name = TextEditingController();
  final _taxId = TextEditingController();
  final _iban = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();

  @override
  void dispose() {
    for (final field in [_name, _taxId, _iban, _email, _phone]) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FinanceForm(
    submit: () => widget.repository.createVendor(
      _name.text.trim(),
      _taxId.text.trim(),
      iban: optionalText(_iban.text),
      email: optionalText(_email.text),
      phone: optionalText(_phone.text),
    ),
    children: [
      TextFormField(
        controller: _name,
        decoration: const InputDecoration(labelText: 'Tedarikçi adı *'),
        validator: requiredText,
      ),
      TextFormField(
        controller: _taxId,
        decoration: const InputDecoration(labelText: 'Vergi numarası *'),
        keyboardType: TextInputType.number,
        validator: validateTaxId,
      ),
      TextFormField(
        controller: _iban,
        decoration: const InputDecoration(labelText: 'IBAN'),
      ),
      TextFormField(
        controller: _email,
        decoration: const InputDecoration(labelText: 'Kurumsal e-posta'),
        keyboardType: TextInputType.emailAddress,
      ),
      TextFormField(
        controller: _phone,
        decoration: const InputDecoration(labelText: 'İş telefonu'),
        keyboardType: TextInputType.phone,
      ),
    ],
  );
}

class _ExpenseForm extends StatefulWidget {
  const _ExpenseForm({required this.repository, required this.vendors});
  final PaymentsPhase3Repository repository;
  final List<FinanceVendor> vendors;

  @override
  State<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<_ExpenseForm> {
  final _invoice = TextEditingController();
  final _invoiceDate = TextEditingController();
  final _dueDate = TextEditingController();
  final _net = TextEditingController();
  final _vat = TextEditingController(text: '0');
  final _description = TextEditingController();
  final _reference = TextEditingController();
  FinanceVendor? _vendor;
  String? _category;
  bool _postInOpenMonth = false;

  @override
  void dispose() {
    for (final field in [
      _invoice,
      _invoiceDate,
      _dueDate,
      _net,
      _vat,
      _description,
      _reference,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FinanceForm(
    submit: () => widget.repository.createExpense((
      vendorId: _vendor!.id,
      invoiceNumber: _invoice.text.trim(),
      invoiceDate: financeDate(_invoiceDate.text)!,
      dueDate: financeDate(_dueDate.text),
      category: _category!,
      net: MoneyInput.parse(_net.text).amount!,
      vat: MoneyInput.parse(_vat.text).amount!,
      description: optionalText(_description.text),
      documentRef: optionalText(_reference.text),
      postInOpenMonth: _postInOpenMonth,
    )),
    successMessage: 'Fatura onaya gönderildi.',
    children: [
      FinanceSelectionField(
        label: 'Tedarikçi *',
        options: widget.vendors,
        value: _vendor,
        labelOf: (vendor) => '${vendor.name} · ${vendor.taxId}',
        onChanged: (vendor) => setState(() => _vendor = vendor),
      ),
      TextFormField(
        controller: _invoice,
        decoration: const InputDecoration(labelText: 'Fatura numarası *'),
        validator: requiredText,
      ),
      FinanceDateField(
        controller: _invoiceDate,
        label: 'Fatura tarihi',
        required: true,
      ),
      FinanceDateField(controller: _dueDate, label: 'Vade tarihi'),
      FinanceSelectionField(
        label: 'Gider kategorisi *',
        options: budgetCategories.keys.toList(),
        value: _category,
        labelOf: (code) => budgetCategories[code]!,
        onChanged: (code) => setState(() => _category = code),
      ),
      SpMoneyFormField(
        controller: _net,
        decoration: const InputDecoration(labelText: 'Net tutar *'),
      ),
      SpMoneyFormField(
        controller: _vat,
        decoration: const InputDecoration(labelText: 'KDV *'),
        positive: false,
        extraValidator: (amount) =>
            amount < Decimal.zero ? 'KDV negatif olamaz.' : null,
      ),
      TextFormField(
        controller: _description,
        decoration: const InputDecoration(labelText: 'Açıklama'),
      ),
      TextFormField(
        controller: _reference,
        decoration: const InputDecoration(labelText: 'Belge referansı'),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Kapalı döneme ait faturayı açık döneme kaydet'),
        value: _postInOpenMonth,
        onChanged: (value) => setState(() => _postInOpenMonth = value == true),
      ),
    ],
  );
}

class _ApprovalLimitForm extends StatefulWidget {
  const _ApprovalLimitForm({required this.repository, required this.limit});
  final PaymentsPhase3Repository repository;
  final Decimal limit;

  @override
  State<_ApprovalLimitForm> createState() => _ApprovalLimitFormState();
}

class _ApprovalLimitFormState extends State<_ApprovalLimitForm> {
  late final _limit = TextEditingController(
    text: widget.limit.toStringAsFixed(2),
  );

  @override
  void dispose() {
    _limit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FinanceForm(
    submit: () => widget.repository.setExpenseApprovalLimit(
      MoneyInput.parse(_limit.text).amount!,
    ),
    children: [
      const Text('Bu limiti aşan faturalar için denetçi onayı gerekir.'),
      SpMoneyFormField(
        controller: _limit,
        decoration: const InputDecoration(labelText: 'Yönetici limiti'),
        positive: false,
        extraValidator: (amount) =>
            amount < Decimal.zero ? 'Limit negatif olamaz.' : null,
      ),
    ],
  );
}
