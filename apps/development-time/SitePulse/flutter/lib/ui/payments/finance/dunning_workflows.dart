import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import 'adjustment_workflows.dart';
import 'finance_workflow.dart';
import '../../components/audit_labels.dart';
import '../../components/tr_formats.dart';

const _kinds = {
  'REMINDER': 'Hatırlatma',
  'WRITTEN_WARNING': 'Yazılı uyarı',
  'IHTARNAME': 'İhtarname',
};
const _channels = {
  'PUSH': 'Uygulama bildirimi',
  'SMS': 'SMS',
  'EMAIL': 'E-posta',
  'WHATSAPP': 'WhatsApp',
  'LETTER': 'Mektup',
};

/// One recipient of the reminder run preview.
String plannedReminderLine(Map<String, dynamic> p) =>
    '${p['unit_label']} · ${p['debtor_name']} · ${p['period']} · '
    '${formatTry(Decimal.parse('${p['amount']}'))} · '
    '${_kinds[p['kind']] ?? 'Bildirim'} (${_channels[p['channel']] ?? 'Diğer kanal'})';

class DunningWorkflowActions extends StatelessWidget {
  const DunningWorkflowActions({
    super.key,
    required this.repository,
    required this.canManage,
    required this.downloadNotice,
    required this.loadDues,
  });

  final PaymentsPhase3Repository repository;
  final bool canManage;
  final Future<void> Function(String dueId) downloadNotice;
  final FinanceDueLookup loadDues;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    children: [
      if (canManage)
        FinanceActionButton(
          id: 'finance_dunning_policy',
          label: 'Hatırlatma planı',
          onPressed: () => openFinancePage<void>(
            context,
            'Hatırlatma planı',
            FinanceDataPanel(
              load: repository.dunningPolicy,
              builder: (_, policy, __) =>
                  _DunningForm(repository: repository, policy: policy),
            ),
          ),
        ),
      FinanceActionButton(
        id: 'finance_dunning_history',
        label: 'Hatırlatma geçmişi',
        onPressed: () => openFinancePage<void>(
          context,
          'Hatırlatma geçmişi',
          FinanceDataPanel(
            load: repository.dunningActions,
            builder: (_, actions, __) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (actions.isEmpty)
                  Text(
                    canManage
                        ? 'Hatırlatma kaydı yok.'
                        : 'Hatırlatma kaydı yok. $managerAddsRecords',
                  ),
                for (final action in actions)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${_kinds[action.kind] ?? 'Bildirim'} · ${_channels[action.channel] ?? 'Diğer kanal'}',
                    ),
                    subtitle: Text(
                      [
                        trDay(action.date),
                        reminderOutcomeLabel(action.outcome),
                        if (action.unitLabel.isNotEmpty) action.unitLabel,
                        if (action.debtorName.isNotEmpty) action.debtorName,
                        if (action.period.isNotEmpty) action.period,
                      ].join(' · '),
                    ),
                    trailing: canManage && action.kind == 'IHTARNAME'
                        ? IconButton(
                            tooltip: 'İhtarname PDF',
                            onPressed: () => downloadNotice(action.dueId),
                            icon: const Icon(Icons.picture_as_pdf_outlined),
                          )
                        : null,
                  ),
              ],
            ),
          ),
        ),
      ),
      if (canManage)
        FinanceActionButton(
          id: 'finance_dunning_notice',
          label: 'İhtarname oluştur',
          onPressed: () async {
            var debtor = '';
            final due = await selectFinanceDue(
              context,
              repository,
              loadDues,
              eligible: (due) => due.daysOverdue > 0,
              onPicked: (unit, name) => debtor = '$unit · $name',
            );
            if (due == null || !context.mounted) return;
            final confirmed = await showSpConfirmDialog(
              context,
              title: 'İhtarname önizleme',
              message:
                  '$debtor\n${due.period} · ${expenseTypeLabel(due.expenseType)}\n'
                  'Açık tutar: ${formatTry(due.totalOutstanding)} · ${due.daysOverdue} gün gecikmiş',
              confirmLabel: 'PDF indir',
            );
            if (confirmed) await downloadNotice(due.dueId);
          },
        ),
    ],
  );
}

class _DunningStepInput {
  _DunningStepInput(DunningStep step, {bool blankDays = false})
    : days = TextEditingController(text: blankDays ? '' : '${step.days}'),
      kind = step.kind,
      channel = step.channel;

  final TextEditingController days;
  String kind;
  String channel;
}

class _DunningForm extends StatefulWidget {
  const _DunningForm({required this.repository, required this.policy});

  final PaymentsPhase3Repository repository;
  final FinanceDunningPolicy policy;

  @override
  State<_DunningForm> createState() => _DunningFormState();
}

class _DunningFormState extends State<_DunningForm> {
  late bool _enabled = widget.policy.enabled;
  late final _steps = widget.policy.steps.map(_DunningStepInput.new).toList();
  final _removed = <_DunningStepInput>[];

  @override
  void dispose() {
    for (final step in [..._steps, ..._removed]) {
      step.days.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final steps = [
      for (final step in _steps)
        (
          days: int.parse(step.days.text.trim()),
          kind: step.kind,
          channel: step.channel,
        ),
    ];
    for (var index = 1; index < steps.length; index++) {
      if (steps[index].days <= steps[index - 1].days) {
        throw const FormatException('Gün sayıları her adımda artmalıdır.');
      }
    }
    await widget.repository.setDunningPolicy((enabled: _enabled, steps: steps));
  }

  @override
  Widget build(BuildContext context) => FinanceForm(
    submit: _save,
    children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Hatırlatma planı etkin'),
        value: _enabled,
        onChanged: (value) => setState(() => _enabled = value),
      ),
      for (final (index, step) in _steps.indexed)
        Column(
          key: ObjectKey(step), // testid-lint: ignore
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [
            const Divider(),
            TextFormField(
              controller: step.days,
              decoration: InputDecoration(
                labelText: '${index + 1}. adımın gecikme günü',
              ),
              keyboardType: TextInputType.number,
              validator: (value) {
                final days = int.tryParse(value?.trim() ?? '');
                return days == null || days < 1 || days > 365
                    ? '1–365 arası gün girin.'
                    : null;
              },
            ),
            FinanceSelectionField(
              label: 'Bildirim türü',
              options: _kinds.keys.toList(),
              labelOf: (kind) => _kinds[kind]!,
              value: step.kind,
              onChanged: (kind) => setState(() => step.kind = kind),
            ),
            FinanceSelectionField(
              label: 'Gönderim kanalı',
              options: _channels.keys.toList(),
              labelOf: (channel) => _channels[channel]!,
              value: step.channel,
              onChanged: (channel) => setState(() => step.channel = channel),
            ),
            if (_steps.length > 1)
              TextButton(
                onPressed: () => setState(() {
                  _steps.remove(step);
                  _removed.add(step);
                }),
                child: const Text('Adımı kaldır'),
              ),
          ],
        ),
      if (_steps.length < 10)
        FinanceActionButton(
          id: 'finance_dunning_add_step',
          label: 'Adım ekle',
          onPressed: () => setState(
            () => _steps.add(
              _DunningStepInput((
                days: 1,
                kind: 'REMINDER',
                channel: 'PUSH',
              ), blankDays: true),
            ),
          ),
        ),
    ],
  );
}
