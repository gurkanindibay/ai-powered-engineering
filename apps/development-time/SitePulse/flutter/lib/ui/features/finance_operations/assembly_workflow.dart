import 'package:flutter/material.dart';
import 'package:sitepulse/domain/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';

import 'finance_workflow.dart';
import 'site_finance_workflows.dart';

const _rules = {
  'SIMPLE': 'Basit çoğunluk',
  'TWO_THIRDS': 'Üçte iki',
  'FOUR_FIFTHS': 'Beşte dört',
  'UNANIMOUS': 'Oy birliği',
};

/// Budgets offered as the first agenda item's link; none when unreadable.
Future<Map<String, String>> _budgetChoices(
  Future<List<OperatingBudget>> Function()? load,
) async {
  if (load == null) return const {};
  try {
    return {
      for (final budget in await load())
        budget.id:
            '${budget.fiscalYear} işletme projesi · ${formatTry(budget.totalAnnualAmount)}',
    };
  } catch (error, stackTrace) {
    AppLogger.warn(
      'Budget choices request failed',
      tag: 'Assembly',
      error: error,
      stackTrace: stackTrace,
    );
    return const {};
  }
}

Future<void> showMeetings(
  BuildContext context,
  FinanceOperationsRepository repo, {
  Future<List<OperatingBudget>> Function()? loadBudgets,
}) => showFinanceWorkflow(
  context,
  title: 'Kurul toplantıları ve oylama',
  load: () async => (await repo.meetings(), await _budgetChoices(loadBudgets)),
  build: (context, data, reload) {
    final (meetings, budgets) = data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        financeAction(
          'finance_ops_new_meeting',
          'Toplantı oluştur',
          () => openFinanceForm(
            context,
            reload,
            title: 'Toplantı oluştur',
            fields: [
              const FinanceField(
                'kind',
                'Toplantı türü',
                initial: 'ORDINARY',
                options: {'ORDINARY': 'Olağan', 'EXTRAORDINARY': 'Olağanüstü'},
              ),
              const FinanceField(
                'call',
                'Çağrı',
                initial: '1',
                options: {'1': 'Birinci çağrı', '2': 'İkinci çağrı'},
              ),
              const FinanceField(
                'scheduled_at',
                'Tarih ve yerel saat (YYYY-AA-GG SS:dd)',
                kind: FinanceFieldKind.dateTime,
              ),
              const FinanceField('location', 'Toplantı yeri'),
              const FinanceField(
                'agenda_titles',
                'Gündem maddeleri (her satıra bir başlık)',
                kind: FinanceFieldKind.multiline,
              ),
              const FinanceField(
                'rule',
                'Oylama kuralı',
                initial: 'SIMPLE',
                options: _rules,
              ),
              if (budgets.isNotEmpty)
                FinanceField(
                  'linked_budget_id',
                  'İlk maddeye bağlanacak bütçe',
                  options: {'': 'Bağlanmasın', ...budgets},
                  optional: true,
                ),
            ],
            save: (body) {
              final titles = body
                  .text('agenda_titles')
                  .split('\n')
                  .map((title) => title.trim())
                  .where((title) => title.isNotEmpty)
                  .toList();
              return repo.createMeeting({
                'kind': body['kind'],
                'call_number': int.parse(body.text('call')),
                'scheduled_at': body['scheduled_at'],
                'location': body['location'],
                'agenda': [
                  for (var i = 0; i < titles.length; i++)
                    {
                      'title': titles[i],
                      'rule': body['rule'],
                      if (i == 0 && body.containsKey('linked_budget_id'))
                        'linked_budget_id': body['linked_budget_id'],
                    },
                ],
              });
            },
          ),
        ),
        financeRows([
          for (final meeting in meetings)
            ListTile(
              title: Text(meeting.text('location')),
              subtitle: Text(_scheduledLabel(context, meeting)),
              trailing: financeAction(
                'finance_ops_meeting_${meeting.id}',
                'Aç',
                () async {
                  await _showMeeting(context, repo, meeting);
                  if (context.mounted) reload();
                },
              ),
            ),
        ], 'Toplantı yok'),
      ],
    );
  },
);

String _scheduledLabel(BuildContext context, FinanceRecord meeting) {
  final time = DateTime.parse(meeting.text('scheduled_at')).toLocal();
  final locale = MaterialLocalizations.of(context);
  return '${locale.formatShortDate(time)} · ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
}

Future<void> _showMeeting(
  BuildContext outer,
  FinanceOperationsRepository repo,
  FinanceRecord meeting,
) => showFinanceWorkflow(
  outer,
  title: meeting.text('location'),
  load: () async => (await repo.meeting(meeting.id), await repo.units()),
  build: (context, data, reload) {
    final (detail, units) = data;
    final quorum = detail.record('quorum');
    final attendees = detail.rows('attendance');
    final unitLabels = unitField(units).options;
    final held = detail.text('status') == 'HELD';
    // The server, whose clock decides, refuses records before the start.
    final started = detail['started'] != false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_scheduledLabel(context, detail)),
        Text(
          quorum['has_quorum'] == true
              ? 'Toplantı yeter sayısı sağlandı'
              : 'Toplantı yeter sayısı sağlanmadı',
        ),
        Text(
          'Bağımsız bölüm ${quorum.text('units_present')} / ${quorum.text('units_total')} · Arsa payı ${quorum.text('land_share_present')} / ${quorum.text('land_share_total')}',
        ),
        if (!started)
          const Text(
            'Toplantı henüz başlamadı; katılım, oy ve karar toplantı saatinden sonra kaydedilir.',
          ),
        if (started && units.isNotEmpty && detail.text('status') != 'CANCELLED')
          financeAction(
            'finance_ops_attendance',
            'Katılım kaydet',
            () => openFinanceForm(
              context,
              reload,
              title: 'Katılım kaydet',
              fields: [
                unitField(units),
                const FinanceField('attendee_name', 'Katılımcı adı'),
                const FinanceField(
                  'proxy',
                  'Katılım biçimi',
                  initial: 'no',
                  options: {'no': 'Asaleten', 'yes': 'Vekâleten'},
                ),
                FinanceField(
                  'held_on',
                  'Toplantı günü (YYYY-AA-GG)',
                  kind: FinanceFieldKind.date,
                  optional: true,
                  initial: detail.text('held_on'),
                ),
              ],
              save: (body) => repo.recordAttendance(meeting.id, {
                if (body.containsKey('held_on')) 'held_on': body['held_on'],
                'attendance': [
                  {
                    'unit_id': body['unit_id'],
                    'attendee_name': body['attendee_name'],
                    'is_proxy': body['proxy'] == 'yes',
                  },
                ],
              }),
            ),
          ),
        for (final attendee in attendees)
          ListTile(
            title: Text(attendee.text('attendee_name')),
            subtitle: Text(
              unitLabels[attendee.text('unit_id')] ?? attendee.text('unit_id'),
            ),
            trailing: Text(
              attendee['is_proxy'] == true ? 'Vekâleten' : 'Asaleten',
            ),
          ),
        for (final item in detail.rows('agenda')) ...[
          ListTile(
            title: Text(item.text('title')),
            subtitle: Text(_rules[item.text('rule')] ?? item.text('rule')),
            trailing: item['decision_id'] != null
                ? const Text('Karara bağlandı')
                : null,
          ),
          if (started && held && item.text('status') == 'OPEN')
            financeActions([
              if (attendees.isNotEmpty)
                financeAction(
                  'finance_ops_vote_${item.id}',
                  'Oy kaydet',
                  () => openFinanceForm(
                    context,
                    reload,
                    title: item.text('title'),
                    fields: [
                      FinanceField(
                        'unit_id',
                        'Katılan bağımsız bölüm',
                        options: {
                          for (final attendee in attendees)
                            attendee.text('unit_id'):
                                unitLabels[attendee.text('unit_id')] ??
                                attendee.text('attendee_name'),
                        },
                      ),
                      const FinanceField(
                        'vote',
                        'Oy',
                        options: {
                          'YES': 'Kabul',
                          'NO': 'Ret',
                          'ABSTAIN': 'Çekimser',
                        },
                      ),
                    ],
                    save: (body) => repo.castVote(item.id, {
                      'votes': [body],
                    }),
                  ),
                ),
              financeAction(
                'finance_ops_close_item_${item.id}',
                'Oylamayı kapat',
                () => openFinanceForm(
                  context,
                  reload,
                  title: item.text('title'),
                  fields: const [
                    FinanceField(
                      'decision_text',
                      'Karar metni',
                      kind: FinanceFieldKind.multiline,
                    ),
                    FinanceField(
                      'attachment_ref',
                      'Ek belge referansı',
                      optional: true,
                    ),
                  ],
                  save: (body) async {
                    final decision = await repo.closeAgendaItem(item.id, body);
                    if (context.mounted) {
                      SpToast.success(
                        context,
                        'Karar defterine kaydedildi · ${decision.text('decision_number')}',
                      );
                    }
                  },
                ),
              ),
            ]),
        ],
      ],
    );
  },
);
