import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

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
            (oldest, r) => r.oldestDaysOverdue > oldest
                ? r.oldestDaysOverdue
                : oldest,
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

class AdjustmentRequestButton extends StatelessWidget {
  const AdjustmentRequestButton({
    super.key,
    required this.repository,
    this.loadDues,
    required this.onSaved,
  });

  final PaymentsPhase3Repository repository;
  final FinanceDueLookup? loadDues;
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
      StatementOpenItem? due;
      if (loadDues case final lookup?) {
        due = await selectFinanceDue(
          context,
          repository,
          lookup,
          eligible: (item) => _openAmount(item, kind) > Decimal.zero,
        );
        if (due == null || !context.mounted) return;
      }
      final saved = await openFinancePage<bool>(
        context,
        adjustmentKindLabel(kind),
        _AdjustmentForm(repository: repository, kind: kind, due: due),
      );
      if (saved == true && context.mounted) onSaved();
    },
  );
}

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
  final StatementOpenItem? due;

  @override
  State<_AdjustmentForm> createState() => _AdjustmentFormState();
}

class _AdjustmentFormState extends State<_AdjustmentForm> {
  final _due = TextEditingController();
  final _amount = TextEditingController();
  final _reason = TextEditingController();

  @override
  void dispose() {
    _due.dispose();
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final due = widget.due;
    final max = due == null ? null : _openAmount(due, widget.kind);
    return FinanceForm(
      submitLabel: 'Onaya gönder',
      successMessage: 'Talep onaya gönderildi.',
      submit: () async {
        try {
          await widget.repository.requestAdjustment(
            due?.dueId ?? _due.text.trim(),
            widget.kind,
            _reason.text.trim(),
            amount: MoneyInput.parse(_amount.text).amount,
          );
        } on ApiException catch (error) {
          if (due == null && error.isNotFound) {
            throw const FormatException(
              'Borç referansı bulunamadı. Referansı kontrol edin.',
            );
          }
          rethrow;
        }
      },
      children: [
        if (due == null)
          TextFormField(
            controller: _due,
            decoration: const InputDecoration(labelText: 'Borç referansı'),
            validator: requiredText,
          )
        else
          Text('${due.period} · ${expenseTypeLabel(due.expenseType)} · Açık tutar ${formatTry(max!)}'),
        SpMoneyFormField(
          controller: _amount,
          required: false,
          decoration: const InputDecoration(
            labelText: 'Talep tutarı',
            helperText: 'Açık tutarın tamamı için boş bırakın.',
          ),
          extraValidator: (amount) =>
              max != null && amount > max ? 'Tutar açık tutarı aşamaz.' : null,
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
