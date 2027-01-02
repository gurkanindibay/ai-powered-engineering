import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../testing/test_id.dart';
import '../../components/sp_dialog_pages.dart';
import '../../components/tr_formats.dart';
import 'finance_workflow.dart';

typedef FinanceDueLookup = Future<ResidentStatement> Function(String unitId);

Future<StatementOpenItem?> selectFinanceDue(
  BuildContext context,
  PaymentsPhase3Repository repository,
  FinanceDueLookup loadDues, {
  required bool Function(StatementOpenItem) eligible,
  void Function(String unitLabel, String debtorName)? onPicked,
}) async {
  return openFinancePage<StatementOpenItem>(
    context,
    'Borç seç',
    FinanceDataPanel(
      load: repository.collectionsWorkspace,
      builder: (context, workspace, _) {
        final units = <String, String>{
          for (final row in workspace.rows) row.unitId: row.unitLabel,
        };
        String summary(String unitId) {
          final rows = workspace.rows.where((r) => r.unitId == unitId);
          final total = rows.fold(
            Decimal.zero,
            (sum, r) => sum + r.totalOutstanding,
          );
          final days = rows.fold(
            0,
            (oldest, r) =>
                r.oldestDaysOverdue > oldest ? r.oldestDaysOverdue : oldest,
          );
          final names = rows.map((r) => r.residentName).toSet().join(', ');
          return '$names · ${formatTry(total)}'
              '${days > 0 ? ' · en eski $days gün gecikmiş' : ''}';
        }

        return Column(
          children: [
            if (units.isEmpty) const Text('Açık borcu olan daire yok.'),
            for (final unit in units.entries)
              ListTile(
                title: Text(unit.value),
                subtitle: Text(summary(unit.key)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final due = await openFinancePage<StatementOpenItem>(
                    context,
                    unit.value,
                    FinanceDataPanel(
                      load: () => loadDues(unit.key),
                      builder: (context, statement, _) {
                        final items = <(StatementDebtor, StatementOpenItem)>[
                          for (final debtor in statement.debtors)
                            for (final item in debtor.openItems.where(eligible))
                              (debtor, item),
                        ];
                        return Column(
                          children: [
                            if (items.isEmpty)
                              const Text('Bu işlem için uygun açık borç yok.'),
                            for (final (debtor, item) in items)
                              ListTile(
                                title: Text('${item.period} · ${debtor.name}'),
                                subtitle: Text(
                                  '${expenseTypeLabel(item.expenseType)} · ${formatTry(item.totalOutstanding)}'
                                  '${item.daysOverdue > 0 ? ' · ${item.daysOverdue} gün gecikmiş' : ''}',
                                ),
                                onTap: () {
                                  onPicked?.call(unit.value, debtor.name);
                                  Navigator.pop(context, item);
                                },
                              ),
                          ],
                        );
                      },
                    ),
                  );
                  if (due != null && context.mounted)
                    Navigator.pop(context, due);
                },
              ),
          ],
        );
      },
    ),
  );
}

String adjustmentKindLabel(AdjustmentKind kind) => switch (kind) {
  AdjustmentKind.penaltyWaiver => 'Gecikme tazminatından vazgeçme',
  AdjustmentKind.principalWriteOff => 'Anapara silme',
};

String adjustmentLabel(AdjustmentItem item) =>
    item.kind == AdjustmentKind.penaltyWaiver.code
    ? adjustmentKindLabel(AdjustmentKind.penaltyWaiver)
    : adjustmentKindLabel(AdjustmentKind.principalWriteOff);

/// The request entry. A site with an accountant files these through the
/// accountant (CL-3), so its manager is told that instead of being offered a
/// form the server refuses (#1846).
class AdjustmentRequestEntry extends StatefulWidget {
  const AdjustmentRequestEntry({
    super.key,
    required this.repository,
    required this.accountant,
    required this.loadDues,
    required this.onSaved,
  });

  final PaymentsPhase3Repository repository;
  final bool accountant;
  final FinanceDueLookup loadDues;
  final VoidCallback onSaved;

  @override
  State<AdjustmentRequestEntry> createState() => _AdjustmentRequestEntryState();
}

class _AdjustmentRequestEntryState extends State<AdjustmentRequestEntry> {
  late final Future<bool> _accountantFiles = _load();

  Future<bool> _load() async {
    if (widget.accountant) return false;
    try {
      return (await widget.repository.siteMode()).hasAccountant;
    } catch (error) {
      // The server still enforces the rule; keep the entry available.
      AppLogger.warn('Site mode could not be read: $error', tag: 'FinanceHub');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _accountantFiles,
    builder: (context, snapshot) => switch (snapshot.data) {
      null => const SizedBox.shrink(),
      true => const Text(
        'Vazgeçme ve silme taleplerini sitenin muhasebecisi açar.',
      ),
      false => AdjustmentRequestButton(
        repository: widget.repository,
        loadDues: widget.loadDues,
        onSaved: widget.onSaved,
      ),
    },
  );
}

class AdjustmentRequestButton extends StatelessWidget {
  const AdjustmentRequestButton({
    super.key,
    required this.repository,
    required this.loadDues,
    required this.onSaved,
  });

  final PaymentsPhase3Repository repository;
  final FinanceDueLookup loadDues;
  final VoidCallback onSaved;

  @override
  Widget build(BuildContext context) => FinanceActionButton(
    id: 'finance_request_adjustment',
    label: 'Yeni vazgeçme veya silme talebi',
    onPressed: () async {
      final kind = await showSpSelection(
        context: context,
        title: 'Talep türü',
        options: AdjustmentKind.values,
        labelOf: adjustmentKindLabel,
      );
      if (kind == null || !context.mounted) return;
      final due = await selectFinanceDue(
        context,
        repository,
        loadDues,
        eligible: (item) => _openAmount(item, kind) > Decimal.zero,
      );
      if (due == null || !context.mounted) return;
      final saved = await openAdjustmentForm(context, repository, kind, due);
      if (saved && context.mounted) onSaved();
    },
  );
}

/// The waiver or write-off request form for one liability; true when sent.
Future<bool> openAdjustmentForm(
  BuildContext context,
  PaymentsPhase3Repository repository,
  AdjustmentKind kind,
  StatementOpenItem due,
) async =>
    await openFinancePage<bool>(
      context,
      adjustmentKindLabel(kind),
      _AdjustmentForm(repository: repository, kind: kind, due: due),
    ) ==
    true;

Decimal _openAmount(StatementOpenItem item, AdjustmentKind kind) =>
    kind == AdjustmentKind.penaltyWaiver
    ? item.penaltyOutstanding
    : item.principalOutstanding;

class _AdjustmentForm extends StatefulWidget {
  const _AdjustmentForm({
    required this.repository,
    required this.kind,
    required this.due,
  });

  final PaymentsPhase3Repository repository;
  final AdjustmentKind kind;
  final StatementOpenItem due;

  @override
  State<_AdjustmentForm> createState() => _AdjustmentFormState();
}

class _AdjustmentFormState extends State<_AdjustmentForm> {
  final _amount = TextEditingController();
  final _reason = TextEditingController();

  void _onAmountChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _amount.addListener(_onAmountChanged);
  }

  @override
  void dispose() {
    _amount.removeListener(_onAmountChanged);
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Decimal? _parsedAmount() {
    final text = _amount.text.trim();
    if (text.isEmpty) return null;
    return MoneyInput.parse(text).amount;
  }

  Decimal? _previewReduction(Decimal max) {
    if (_amount.text.trim().isEmpty) return max;
    final parsed = _parsedAmount();
    if (parsed == null || parsed <= Decimal.zero || parsed > max) return null;
    return parsed;
  }

  @override
  Widget build(BuildContext context) {
    final due = widget.due;
    final max = _openAmount(due, widget.kind);
    final reduction = _previewReduction(max);
    return FinanceForm(
      submitLabel: 'Onaya gönder',
      successMessage:
          'Talep onaya gönderildi. Onay: site yöneticisi veya muhasebeci.',
      submit: () => widget.repository.requestAdjustment(
        due.dueId,
        widget.kind,
        _reason.text.trim(),
        amount: _parsedAmount(),
      ),
      children: [
        Text(
          '${due.period} · ${expenseTypeLabel(due.expenseType)} · Açık tutar ${formatTry(max)}',
        ),
        SpMoneyFormField(
          controller: _amount,
          required: false,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          decoration: const InputDecoration(
            labelText: 'Talep tutarı',
            helperText: 'Açık tutarın tamamı için boş bırakın.',
          ),
          extraValidator: (amount) =>
              amount > max ? 'Tutar açık tutarı aşamaz.' : null,
        ),
        if (reduction != null)
          testId(
            'adjustment_debt_preview',
            Text(
              key: const Key('adjustment_debt_preview'),
              'Borç: ${formatTry(due.totalOutstanding)} → ${formatTry(due.totalOutstanding - reduction)}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        TextFormField(
          controller: _reason,
          decoration: const InputDecoration(labelText: 'Gerekçe'),
          maxLines: 3,
          validator: (value) => requiredText(value, 5),
        ),
      ],
    );
  }
}
