import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../components/site_today.dart';
import '../../components/sp_dialog_pages.dart';
import '../../components/tr_formats.dart';
import '../../design_system/sp_filter_chip.dart';
import '../../design_system/sp_feedback.dart';
import '../../../testing/test_id.dart';
import 'finance_workflow.dart';
import 'ledger_journal_formats.dart';
import 'receipt_drill_down.dart';

export 'receipt_drill_down.dart';

class LedgerWorkflowActions extends StatelessWidget {
  const LedgerWorkflowActions({
    super.key,
    required this.repository,
    this.paymentsRepository,
    required this.canManage,
    this.canReadBankLines = false,
    required this.refreshLedger,
  });

  final PaymentsPhase3Repository repository;
  final PaymentsRepository? paymentsRepository;
  final bool canManage;
  final bool canReadBankLines;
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
              paymentsRepository: paymentsRepository,
              canManage: canManage,
              canReadBankLines: canReadBankLines,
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
              _KpiCard([
                SpMetricValue(
                  label: '${report.year} · Toplam bütçe',
                  value: formatTry(report.totalBudgeted),
                ),
                SpMetricValue(
                  label: 'Toplam gerçekleşen',
                  value: formatTry(report.totalActual),
                ),
              ]),
              const Text(
                'Gerçekleşen yalnızca gider bütçelerini izler; aidat '
                'tahsilatları bu toplama girmez.',
              ),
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
              _KpiCard([
                SpMetricValue(
                  label: '${report.year} · Hedef',
                  value: formatTry(report.target),
                ),
                SpMetricValue(
                  label: 'Ayrılan',
                  value: formatTry(report.allocated),
                ),
                SpMetricValue(
                  label: 'Kullanılan',
                  value: formatTry(report.used),
                ),
                SpMetricValue(
                  label: 'Bakiye',
                  value: formatTry(report.balance),
                ),
              ]),
              if (report.target == Decimal.zero &&
                  report.allocated == Decimal.zero &&
                  report.used == Decimal.zero)
                const Text(
                  'Bu yıl için yedek akçe hedefi veya hareketi yok. Yedek '
                  'akçe ayırdığınızda tutarlar burada görünür.',
                ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// Headline figures of one report, side by side in a card.
class _KpiCard extends StatelessWidget {
  const _KpiCard(this.figures);
  final List<Widget> figures;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Wrap(
        spacing: AppSpacing.xl,
        runSpacing: AppSpacing.md,
        children: figures,
      ),
    ),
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

/// The ledger entries of one unit.
Future<void> openUnitJournal(
  BuildContext context, {
  required PaymentsPhase3Repository repository,
  PaymentsRepository? paymentsRepository,
  required String unitId,
  required String unitLabel,
  bool canReadBankLines = false,
}) => openFinancePage<void>(
  context,
  '$unitLabel yevmiye kayıtları',
  _JournalPage(
    repository: repository,
    paymentsRepository: paymentsRepository,
    canManage: false,
    canReadBankLines: canReadBankLines,
    onChanged: () {},
    unitId: unitId,
  ),
);

/// The ledger movements (muavin) of one account.
Future<void> openAccountJournal(
  BuildContext context, {
  required PaymentsPhase3Repository repository,
  PaymentsRepository? paymentsRepository,
  required String code,
  required String name,
  bool canReadBankLines = false,
}) => openFinancePage<void>(
  context,
  '$code $name muavin',
  _JournalPage(
    repository: repository,
    paymentsRepository: paymentsRepository,
    canManage: false,
    canReadBankLines: canReadBankLines,
    onChanged: () {},
    accountCode: code,
  ),
);

class _JournalPage extends StatefulWidget {
  const _JournalPage({
    required this.repository,
    this.paymentsRepository,
    required this.canManage,
    this.canReadBankLines = false,
    required this.onChanged,
    this.unitId,
    this.accountCode,
  });

  final PaymentsPhase3Repository repository;
  final PaymentsRepository? paymentsRepository;
  final bool canManage;
  final bool canReadBankLines;
  final VoidCallback onChanged;

  /// Only this unit's entries when set.
  final String? unitId;

  /// Only entries with a line on this account when set.
  final String? accountCode;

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
  String? _source;
  String? _unitFilter;
  DateTime _today = cachedSiteToday() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _from.addListener(_updateRangeValidity);
    _to.addListener(_updateRangeValidity);
    loadSiteToday().then((today) {
      if (mounted && today != null) setState(() => _today = today);
    });
  }

  void _updateRangeValidity() {
    final start = financeDate(_from.text);
    final end = financeDate(_to.text);
    final invalid = start != null && end != null && end.isBefore(start);
    if (invalid != _invalidRange) setState(() => _invalidRange = invalid);
  }

  @override
  void dispose() {
    _from.removeListener(_updateRangeValidity);
    _to.removeListener(_updateRangeValidity);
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
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (var offset = 0; offset < 3; offset++)
                  Builder(builder: (context) {
                    final start = DateTime(_today.year, _today.month - offset);
                    final end = DateTime(start.year, start.month + 1, 0);
                    final month = DateFormat('yyyy-MM').format(start);
                    return SpFilterChip(
                      id: 'finance_journal_month_$month',
                      label: trMonthLabel(month),
                      selected: _start == start && _end == end,
                      onSelected: () {
                        setState(() {
                          _from.text = financeDateText(start);
                          _to.text = financeDateText(end);
                          _start = start;
                          _end = end;
                          _invalidRange = false;
                        });
                        _filter.currentState?.validate();
                      },
                    );
                  }),
              ],
            ),
            FinanceDateField(controller: _from, label: 'Başlangıç tarihi'),
            FinanceDateField(controller: _to, label: 'Bitiş tarihi'),
          ],
        ),
      ),
      if (_invalidRange) const Text('Bitiş tarihi başlangıçtan önce olamaz.'),
      FinanceActionButton(
        id: 'finance_journal_filter',
        label: 'Tarihe göre filtrele',
        onPressed: _invalidRange ? null : () {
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
        builder: (_, loaded, __) {
          // ISO dates sort as text; newest first.
          final rows =
              loaded
                  .where(
                    (entry) =>
                        widget.unitId == null || entry.unitId == widget.unitId,
                  )
                  .where(
                    (entry) =>
                        widget.accountCode == null ||
                        entry.lines.any(
                          (line) => line.code == widget.accountCode,
                        ),
                  )
                  .toList()
                ..sort((a, b) => b.date.compareTo(a.date));
          final flats = <String, String>{
            for (final entry in rows)
              if (entry.unitId case final id?)
                if (entry.unitLabel case final label?) id: label,
          };
          final unitOptions = Map.fromEntries(
            flats.entries.toList()
              ..sort((a, b) => compareFlatLabels(a.value, b.value)),
          );
          final sources = {for (final entry in rows) entry.source}.toList();
          final visible = rows.where(
            (entry) =>
                (_source == null || entry.source == _source) &&
                (_unitFilter == null || entry.unitId == _unitFilter),
          );
          final summaryCounts = <String, int>{};
          var filteredBalance = Decimal.zero;
          for (final entry in visible) {
            summaryCounts.update(
              _summarySourceLabel(entry.source),
              (count) => count + 1,
              ifAbsent: () => 1,
            );
            for (final line in entry.lines) {
              if (line.code == '120') {
                filteredBalance += line.debit - line.credit;
              }
            }
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.unitId == null &&
                  (unitOptions.isNotEmpty || _unitFilter != null)) ...[
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    testId(
                      'finance_journal_unit_filter',
                      OutlinedButton.icon(
                        key: const Key('finance_journal_unit_filter'),
                        icon: const Icon(Icons.apartment_outlined, size: 16),
                        label: Text(
                          _unitFilter == null
                              ? 'Daire filtrele'
                              : unitOptions[_unitFilter] ?? 'Seçili daire',
                        ),
                        onPressed: () async {
                          final choice = await showSpSelection<String>(
                            context: context,
                            title: 'Daire seçin',
                            options: ['', ...unitOptions.keys],
                            selected: _unitFilter ?? '',
                            labelOf: (id) => id.isEmpty
                                ? 'Tüm daireler'
                                : unitOptions[id] ?? id,
                          );
                          if (choice == null || !mounted) return;
                          setState(
                            () => _unitFilter = choice.isEmpty ? null : choice,
                          );
                        },
                      ),
                    ),
                    if (_unitFilter != null)
                      TextButton(
                        onPressed: () => setState(() => _unitFilter = null),
                        child: const Text('Temizle'),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (sources.length > 1)
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final source in [null, ...sources])
                      SpFilterChip(
                        id: 'finance_journal_type_${source ?? 'all'}',
                        label: source == null ? 'Tümü' : _sourceLabel(source),
                        selected: _source == source,
                        onSelected: () => setState(() => _source = source),
                      ),
                  ],
                ),
              if (visible.isNotEmpty)
                testId(
                  'finance_journal_filtered_summary',
                  Text(
                    key: const Key('finance_journal_filtered_summary'),
                    '${visible.length} kayıt'
                    '${summaryCounts.isEmpty ? '' : ' (${summaryCounts.entries.map((e) => '${e.value} ${e.key}').join(', ')})'}'
                    ' · Filtreli bakiye: ${formatTry(filteredBalance)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (visible.isEmpty) const Text('Yevmiye kaydı yok.'),
              for (final entry in visible)
                ExpansionTile(
                  key: entry.id.isEmpty
                      ? null
                      : ValueKey(entry.id), // testid-lint: ignore
                  title: Text(_cleanJournalDescription(entry.description)),
                  subtitle: Text(
                    [
                      _journalDate(entry.date),
                      if (entry.unitLabel case final unit?) unit,
                      _sourceLabel(entry.source),
                      if (!_internalReferences.contains(entry.source))
                        entry.reference,
                    ].join(' · '),
                  ),
                  trailing: Text(journalAmount(entry)),
                  children: [
                    if (entry.source == 'RECEIPT' || entry.source == 'REVERSAL')
                      FinanceActionButton(
                        id: 'finance_receipt_${entry.reference}',
                        label: '${entry.reference} makbuz detayı',
                        onPressed: () => openFinancePage<void>(
                          context,
                          entry.reference,
                          ReceiptDrillDown(
                            receiptNumber: entry.reference,
                            repository: widget.paymentsRepository,
                            canManage: widget.canManage,
                            canReadBankLines: widget.canReadBankLines,
                          ),
                        ),
                      ),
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
          );
        },
      ),
    ],
  );
}

/// Sources whose reference is an internal row number, not a document number.
const _internalReferences = {
  'ACCRUAL',
  'PENALTY',
  'PENALTY_REVERSAL',
  'ADVANCE_USE',
  'WAIVER',
  'WRITE_OFF',
  'CANCELLATION',
  'CREDIT_NOTE',
  'EXPENSE_PAYMENT',
};

/// `2026-11-19` as `19.11.2026`.
String _journalDate(String isoDate) => trDay(isoDate);

/// Strips internal trailing ids from generated journal descriptions
/// (e.g. `Gecikme tazminatı · 21`) while preserving invoice numbers like `#123`.
String _cleanJournalDescription(String description) =>
    description.replaceFirst(RegExp(r'\s*·\s*\d+\s*$'), '').trim();

String _summarySourceLabel(String source) => switch (source) {
  'ACCRUAL' => 'tahakkuk',
  'PENALTY' => 'gecikme',
  'RECEIPT' => 'tahsilat',
  'REVERSAL' => 'ters kayıt',
  'WAIVER' => 'af',
  'WRITE_OFF' => 'silme',
  _ => _sourceLabel(source).toLowerCase(),
};

String _sourceLabel(String source) => switch (source) {
  'ACCRUAL' => 'Tahakkuk',
  'PENALTY' => 'Gecikme tazminatı',
  'PENALTY_REVERSAL' => 'Tazminat iptali',
  'RECEIPT' => 'Tahsilat',
  'REVERSAL' => 'Ters kayıt',
  'ADVANCE_USE' => 'Avans mahsubu',
  'WAIVER' => 'Af',
  'WRITE_OFF' => 'Alacak silme',
  'EXPENSE' => 'Gider',
  'EXPENSE_PAYMENT' => 'Gider ödemesi',
  'CAPITAL_DISBURSEMENT' => 'Yatırım ödemesi',
  'CANCELLATION' => 'İptal',
  'CREDIT_NOTE' => 'Alacak dekontu',
  'PAYMENT_PLAN' => 'Ödeme planı',
  'MANUAL' => 'Elle kayıt',
  _ => _journalKinds[source] ?? 'Diğer kayıt',
};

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
        // Opening balances are entered on their own screen (SPEC-010 OB-13).
        options: _journalKinds.keys.where((k) => k != 'OPENING').toList(),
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
