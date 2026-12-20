import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import 'finance_workflow.dart';

class LedgerWorkflowActions extends StatelessWidget {
  const LedgerWorkflowActions({
    super.key,
    required this.repository,
    required this.canManage,
    required this.refreshLedger,
  });

  final PaymentsPhase3Repository repository;
  final bool canManage;
  final VoidCallback refreshLedger;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    children: [
      FinanceActionButton(
        id: 'finance_journal',
        label: 'Yevmiye kayıtları',
        onPressed: () async {
          await openFinancePage<void>(
            context,
            'Yevmiye kayıtları',
            _JournalPage(
              repository: repository,
              canManage: canManage,
              onChanged: refreshLedger,
            ),
          );
        },
      ),
      FinanceActionButton(
        id: 'finance_budget_report',
        label: 'Bütçe ve gerçekleşen',
        onPressed: () => openFinancePage<void>(
          context,
          'Bütçe ve gerçekleşen',
          _AnnualReport<FinanceBudgetReport>(
            load: repository.financeBudgetReport,
            summary: (report) => [
              Text(
                '${report.year} · Toplam bütçe ${formatTry(report.totalBudgeted)}',
              ),
              Text('Toplam gerçekleşen ${formatTry(report.totalActual)}'),
              if (report.rows.isEmpty)
                const Text('Bu yıl için bütçe veya gider yok.'),
              for (final row in report.rows)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(budgetCategories[row.category] ?? row.category),
                  subtitle: Text(
                    'Bütçe ${formatTry(row.budgeted)} · '
                    'Gerçekleşen ${formatTry(row.actual)} · Fark ${formatTry(row.variance)}',
                  ),
                ),
            ],
          ),
        ),
      ),
      FinanceActionButton(
        id: 'finance_reserve_report',
        label: 'Yedek akçe',
        onPressed: () => openFinancePage<void>(
          context,
          'Yedek akçe',
          _AnnualReport<FinanceReserveReport>(
            load: repository.financeReserveReport,
            summary: (report) => [
              Text('${report.year} · Hedef ${formatTry(report.target)}'),
              Text('Ayrılan ${formatTry(report.allocated)}'),
              Text('Kullanılan ${formatTry(report.used)}'),
              Text('Bakiye ${formatTry(report.balance)}'),
            ],
          ),
        ),
      ),
    ],
  );
}

class _AnnualReport<T> extends StatefulWidget {
  const _AnnualReport({required this.load, required this.summary});
  final Future<T> Function(int) load;
  final List<Widget> Function(T) summary;

  @override
  State<_AnnualReport<T>> createState() => _AnnualReportState<T>();
}

class _AnnualReportState<T> extends State<_AnnualReport<T>> {
  int _year = DateTime.now().year;
  final _form = GlobalKey<FormState>(); // testid-lint: ignore
  late final _input = TextEditingController(text: _year.toString());

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: AppSpacing.md,
    children: [
      Form(
        key: _form,
        child: TextFormField(
          controller: _input,
          decoration: const InputDecoration(labelText: 'Mali yıl'),
          keyboardType: TextInputType.number,
          validator: (text) {
            final year = int.tryParse(text?.trim() ?? '');
            return year == null || year < 1900 || year > 9999
                ? 'Geçerli bir yıl girin.'
                : null;
          },
        ),
      ),
      FinanceActionButton(
        id: 'finance_report_load',
        label: 'Yılı göster',
        onPressed: () {
          if (_form.currentState!.validate()) {
            setState(() => _year = int.parse(_input.text.trim()));
          }
        },
      ),
      FinanceDataPanel<T>(
        key: ValueKey(_year), // testid-lint: ignore
        load: () => widget.load(_year),
        builder: (_, report, __) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.sm,
          children: widget.summary(report),
        ),
      ),
    ],
  );
}

class _JournalPage extends StatefulWidget {
  const _JournalPage({
    required this.repository,
    required this.canManage,
    required this.onChanged,
  });

  final PaymentsPhase3Repository repository;
  final bool canManage;
  final VoidCallback onChanged;

  @override
  State<_JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<_JournalPage> {
  final _filter = GlobalKey<FormState>(); // testid-lint: ignore
  final _from = TextEditingController();
  final _to = TextEditingController();
  DateTime? _start;
  DateTime? _end;
  bool _changed = false;
  bool _invalidRange = false;

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppSpacing.md,
    children: [
      if (widget.canManage)
        FinanceActionButton(
          id: 'finance_new_journal',
          label: 'Yeni yevmiye kaydı',
          onPressed: () async {
            final saved = await openFinancePage<bool>(
              context,
              'Yeni yevmiye kaydı',
              FinanceDataPanel(
                load: widget.repository.financeAccounts,
                builder: (_, accounts, __) => _JournalForm(
                  repository: widget.repository,
                  accounts: accounts,
                ),
              ),
            );
            if (saved == true && mounted) {
              setState(() => _changed = !_changed);
              widget.onChanged();
            }
          },
        ),
      Form(
        key: _filter,
        child: Column(
          spacing: AppSpacing.md,
          children: [
            FinanceDateField(controller: _from, label: 'Başlangıç tarihi'),
            FinanceDateField(controller: _to, label: 'Bitiş tarihi'),
          ],
        ),
      ),
      if (_invalidRange) const Text('Bitiş tarihi başlangıçtan önce olamaz.'),
      FinanceActionButton(
        id: 'finance_journal_filter',
        label: 'Tarihe göre filtrele',
        onPressed: () {
          if (!_filter.currentState!.validate()) return;
          final start = financeDate(_from.text);
          final end = financeDate(_to.text);
          final invalidRange =
              start != null && end != null && end.isBefore(start);
          setState(() {
            _invalidRange = invalidRange;
            if (!invalidRange) {
              _start = start;
              _end = end;
            }
          });
        },
      ),
      FinanceDataPanel(
        key: ValueKey((_start, _end, _changed)), // testid-lint: ignore
        load: () => widget.repository.journalEntries(from: _start, to: _end),
        builder: (_, rows, __) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (rows.isEmpty) const Text('Yevmiye kaydı yok.'),
            for (final entry in rows)
              ExpansionTile(
                title: Text(entry.description),
                subtitle: Text(
                  '${entry.date} · ${entry.reference} · ${entry.source}',
                ),
                children: [
                  for (final line in entry.lines)
                    ListTile(
                      title: Text('${line.code} · ${line.name}'),
                      subtitle: Text(
                        'Borç ${formatTry(line.debit)} · Alacak ${formatTry(line.credit)}',
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    ],
  );
}

const _journalKinds = {
  'GENERAL': 'Genel',
  'OPENING': 'Açılış',
  'RESERVE_ALLOCATION': 'Yedek akçe ayırma',
  'RESERVE_USE': 'Yedek akçe kullanımı',
  'BANK_FEE': 'Banka masrafı',
};

class _PostingInput {
  final amount = TextEditingController();
  FinanceAccount? account;
  bool debit;

  _PostingInput({required this.debit});
}

class _JournalForm extends StatefulWidget {
  const _JournalForm({required this.repository, required this.accounts});
  final PaymentsPhase3Repository repository;
  final List<FinanceAccount> accounts;

  @override
  State<_JournalForm> createState() => _JournalFormState();
}

class _JournalFormState extends State<_JournalForm> {
  final _date = TextEditingController();
  final _description = TextEditingController();
  String _kind = 'GENERAL';
  final _lines = [_PostingInput(debit: true), _PostingInput(debit: false)];
  final _removed = <_PostingInput>[];

  @override
  void dispose() {
    _date.dispose();
    _description.dispose();
    for (final line in [..._lines, ..._removed]) {
      line.amount.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final lines = <JournalPosting>[
      for (final line in _lines)
        (
          code: line.account!.code,
          debit: line.debit
              ? MoneyInput.parse(line.amount.text).amount!
              : Decimal.zero,
          credit: line.debit
              ? Decimal.zero
              : MoneyInput.parse(line.amount.text).amount!,
        ),
    ];
    final net = lines.fold(
      Decimal.zero,
      (sum, line) => sum + line.debit - line.credit,
    );
    if (net != Decimal.zero)
      throw const FormatException('Borç ve alacak toplamları eşit olmalıdır.');
    await widget.repository.createJournalEntry((
      date: financeDate(_date.text),
      kind: _kind,
      description: _description.text.trim(),
      lines: lines,
    ));
  }

  @override
  Widget build(BuildContext context) => FinanceForm(
    submit: _save,
    children: [
      FinanceDateField(controller: _date, label: 'Kayıt tarihi'),
      TextFormField(
        controller: _description,
        decoration: const InputDecoration(labelText: 'Kayıt açıklaması'),
        validator: (value) => requiredText(value, 3),
      ),
      FinanceSelectionField(
        label: 'Kayıt türü',
        options: _journalKinds.keys.toList(),
        labelOf: (kind) => _journalKinds[kind]!,
        value: _kind,
        onChanged: (kind) => setState(() => _kind = kind),
      ),
      for (final line in _lines)
        Column(
          key: ObjectKey(line), // testid-lint: ignore
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [
            const Divider(),
            FinanceSelectionField(
              label: 'Hesap',
              options: widget.accounts,
              labelOf: (account) => '${account.code} · ${account.name}',
              value: line.account,
              onChanged: (account) => setState(() => line.account = account),
            ),
            FinanceSelectionField(
              label: 'Kayıt yönü',
              options: const [true, false],
              labelOf: (debit) => debit ? 'Borç' : 'Alacak',
              value: line.debit,
              onChanged: (debit) => setState(() => line.debit = debit),
            ),
            SpMoneyFormField(
              controller: line.amount,
              decoration: InputDecoration(
                labelText: line.debit ? 'Borç tutarı' : 'Alacak tutarı',
              ),
            ),
            if (_lines.length > 2)
              TextButton(
                onPressed: () => setState(() {
                  _lines.remove(line);
                  _removed.add(line);
                }),
                child: const Text('Satırı kaldır'),
              ),
          ],
        ),
      FinanceActionButton(
        id: 'finance_journal_add_line',
        label: 'Satır ekle',
        onPressed: () => setState(() => _lines.add(_PostingInput(debit: true))),
      ),
    ],
  );
}
