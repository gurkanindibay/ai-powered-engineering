import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/design_system/sp_error_state.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse/ui/design_system/sp_filter_chip.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_skeleton.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../../testing/test_id.dart';

import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';

/// Aging buckets of the workspace, in the order the filter shows them.
const _buckets = <String, String>{
  'current': 'Vadesi gelmemiş',
  '1_30': '1-30 gün',
  '31_60': '31-60 gün',
  '60_plus': '60+ gün',
};
const _allPeriodFilter = '__all_periods__';
const _allBlockFilter = '__all_blocks__';

String _debtorLabel(String debtorType) =>
    debtorType == 'TENANT' ? 'Kiracı' : 'Kat Maliki';

/// A server day (`yyyy-MM-dd`) in the Turkish day-month-year form.
String _dayText(String day) {
  final parsed = DateTime.tryParse(day);
  return parsed == null ? day : DateFormat('dd.MM.yyyy').format(parsed);
}

/// Collections workspace (STORY-11-15): every unit that owes money, by debt age.
///
/// A period answers "what did we bill?"; this list answers "who still owes what,
/// today?" and does not depend on a period being open or closed. Each debtor row
/// offers the four collector actions: reminder, promise to pay, installment plan
/// and legal handover.
class CollectionsWorkspacePanel extends StatefulWidget {
  /// Period name to filter by when the panel opens (linked from the period table).
  final String? initialPeriod;
  final PaymentsPhase3Repository? repository;
  final VoidCallback? onLegalCaseSelected;

  /// Bump to reload the list after a change made outside this panel.
  final int revision;

  const CollectionsWorkspacePanel({
    super.key,
    this.initialPeriod,
    this.repository,
    this.onLegalCaseSelected,
    this.revision = 0,
  });

  @override
  State<CollectionsWorkspacePanel> createState() =>
      _CollectionsWorkspacePanelState();
}

class _CollectionsWorkspacePanelState extends State<CollectionsWorkspacePanel> {
  String? _period;
  String? _blockId;
  String? _bucket;
  CollectionsWorkspaceData? _data;
  Object? _error;
  bool _loading = true;
  int _generation = 0;

  /// Periods and blocks seen so far, so a filter never hides its own alternatives.
  final Set<String> _periods = {};
  final Map<String, String> _blocks = {};

  PaymentsPhase3Repository get _repo =>
      widget.repository ?? RepositoryRegistry.paymentsPhase3();

  @override
  void initState() {
    super.initState();
    _period = widget.initialPeriod;
    _load();
  }

  @override
  void didUpdateWidget(covariant CollectionsWorkspacePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialPeriod != widget.initialPeriod) {
      _period = widget.initialPeriod;
      _load();
    } else if (oldWidget.revision != widget.revision) {
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _data = null;
    });
    try {
      final data = await _repo.collectionsWorkspace(
        period: _period,
        blockId: _blockId,
        bucket: _bucket,
      );
      if (!mounted || generation != _generation) return;
      for (final row in data.rows) {
        _periods.addAll(row.periods.map((p) => p.period));
        _blocks[row.blockId] = row.blockLabel;
      }
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _setFilter({String? period, String? blockId, String? bucket}) {
    _period = period;
    _blockId = blockId;
    _bucket = bucket;
    _load();
  }

  Future<bool> _run(Future<void> Function() action, String success) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      if (!mounted) return false;
      SpToast.showOn(messenger, success, ToastKind.success);
      await _load();
      return true;
    } catch (error) {
      if (!mounted) return false;
      SpToast.showOn(
        messenger,
        AppStrings.userErrorMessage(error),
        ToastKind.error,
      );
      return false;
    }
  }

  Future<void> _remind(CollectionsDebtorRow row) async {
    final ok = await showSpConfirmDialog(
      context,
      title: 'Hatırlatma gönder',
      message:
          '${row.residentName} (${_debtorLabel(row.debtorType)}) · ${row.unitLabel} için '
          '${formatTry(row.overdueOutstanding)} tutarındaki gecikmiş borç hatırlatılacak.',
      confirmLabel: 'Gönder',
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final status = await _repo.sendCollectionReminder(
        row.unitId,
        debtorType: row.debtorType,
      );
      if (!mounted) return;
      final (message, kind) = switch (status) {
        'SENT' => ('Hatırlatma gönderildi.', ToastKind.success),
        'ALREADY_SENT' => (AppStrings.reminderAlreadySentToday, ToastKind.info),
        _ => (
          'Hatırlatma gönderilemedi ($status). Sakinin iletişim izni olmayabilir.',
          ToastKind.warning,
        ),
      };
      SpToast.showOn(messenger, message, kind);
      await _load();
    } catch (error) {
      if (!mounted) return;
      SpToast.showOn(
        messenger,
        AppStrings.userErrorMessage(error),
        ToastKind.error,
      );
    }
  }

  Future<void> _promise(CollectionsDebtorRow row) async {
    final result = await showSpPage<_PromiseInput>(
      context: context,
      builder: (_) => _PromisePage(row: row),
    );
    if (result == null || !mounted) return;
    await _run(
      () => _repo.recordPaymentPromise(
        row.unitId,
        result.amount,
        result.date,
        debtorType: row.debtorType,
        note: result.note,
      ),
      'Ödeme sözü kaydedildi.',
    );
  }

  Future<void> _plan(CollectionsDebtorRow row) async {
    final result = await showSpPage<_PlanInput>(
      context: context,
      builder: (_) => _PlanPage(row: row),
    );
    if (result == null || !mounted) return;
    await _run(
      () => _repo.createPaymentPlan(
        row.unitId,
        debtorType: row.debtorType,
        installmentCount: result.count,
        firstDueDate: result.firstDue,
        approvedBy: result.approvedBy,
      ),
      'Taksit planı oluşturuldu.',
    );
  }

  Future<void> _legal(CollectionsDebtorRow row) async {
    if (row.caseId != null) {
      widget.onLegalCaseSelected?.call();
      return;
    }
    final ok = await showSpConfirmDialog(
      context,
      title: 'İcra sürecini başlat',
      message:
          '${row.residentName} (${_debtorLabel(row.debtorType)}) · ${row.unitLabel} için '
          '${formatTry(row.overdueOutstanding)} tutarındaki gecikmiş borç adına tahsilat dosyası açılacak. '
          'Bu işlem dosya geçmişine kaydedilir.',
      confirmLabel: 'Dosya aç',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final opened = await _run(
      () => _repo.openCollectionCase(row.unitId, debtorType: row.debtorType),
      'Tahsilat dosyası açıldı.',
    );
    if (opened && mounted) widget.onLegalCaseSelected?.call();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        testId(
          'collections_workspace_title',
          Text(
            'Tahsilat çalışma alanı',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Geç ödeyenler borç yaşına göre takip edilir; dönemi açık tutmak gerekmez.',
          style: TextStyle(color: AppColors.textSecondary(context)),
        ),
        const SizedBox(height: 12),
        _filters(context),
        const SizedBox(height: 12),
        if (_loading)
          testId('collections_workspace_loading', const SpSkeletonList())
        else if (_error != null)
          testId(
            'collections_workspace_error',
            SpErrorState(
              error: _error,
              title: 'Tahsilat listesi yüklenemedi',
              message: 'Borçlu listesi alınamadı. Verileriniz değişmedi.',
              onRetry: _load,
            ),
          )
        else if (data != null) ...[
          testId(
            'collections_workspace_total',
            Text(
              '${data.rows.length} borçlu · toplam ${formatTry(data.totalOutstanding)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 8),
          if (data.rows.isEmpty)
            testId(
              'collections_workspace_empty',
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('Bu filtreyle eşleşen borçlu daire yok.'),
              ),
            )
          else
            for (final row in data.rows) _debtorCard(context, row),
        ],
      ],
    );
  }

  Widget _filters(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SpFilterChip(
          id: 'collections_bucket_all',
          label: 'Tüm yaşlar',
          selected: _bucket == null,
          onSelected: () =>
              _setFilter(period: _period, blockId: _blockId, bucket: null),
        ),
        for (final entry in _buckets.entries)
          SpFilterChip(
            id: 'collections_bucket_${entry.key}',
            label: entry.value,
            selected: _bucket == entry.key,
            onSelected: () => _setFilter(
              period: _period,
              blockId: _blockId,
              bucket: entry.key,
            ),
          ),
        testId(
          'collections_filter_period',
          OutlinedButton.icon(
            key: const Key('collections_filter_period'),
            icon: const Icon(Icons.event_note_outlined, size: 18),
            label: Text(_period ?? 'Tüm dönemler'),
            onPressed: () async {
              final picked = await showSpSelection<String>(
                context: context,
                title: 'Dönem',
                options: [_allPeriodFilter, ...(_periods.toList()..sort(comparePeriodLabels))],
                labelOf: (p) => p == _allPeriodFilter ? 'Tüm dönemler' : p,
                selected: _period ?? _allPeriodFilter,
              );
              if (!mounted || picked == null) return;
              final period = picked == _allPeriodFilter ? null : picked;
              if (period == _period) return;
              _setFilter(period: period, blockId: _blockId, bucket: _bucket);
            },
          ),
        ),
        testId(
          'collections_filter_block',
          OutlinedButton.icon(
            key: const Key('collections_filter_block'),
            icon: const Icon(Icons.apartment_outlined, size: 18),
            label: Text(
              _blockId == null
                  ? 'Tüm bloklar'
                  : (_blocks[_blockId] ?? _blockId!),
            ),
            onPressed: () async {
              final picked = await showSpSelection<String>(
                context: context,
                title: 'Blok',
                options: [_allBlockFilter, ..._blocks.keys],
                labelOf: (id) =>
                    id == _allBlockFilter ? 'Tüm bloklar' : _blocks[id]!,
                selected: _blockId ?? _allBlockFilter,
              );
              if (!mounted || picked == null) return;
              final blockId = picked == _allBlockFilter ? null : picked;
              if (blockId == _blockId) return;
              _setFilter(period: _period, blockId: blockId, bucket: _bucket);
            },
          ),
        ),
      ],
    );
  }

  Widget _debtorCard(BuildContext context, CollectionsDebtorRow row) {
    final muted = TextStyle(
      color: AppColors.textSecondary(context),
      fontSize: 13,
    );
    return testId(
      'collections_row_${row.unitId}_${row.debtorType.toLowerCase()}',
      Card(
        key: Key(
          'collections_row_${row.unitId}_${row.debtorType.toLowerCase()}',
        ),
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${row.unitLabel} · ${row.residentName} (${_debtorLabel(row.debtorType)})',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    formatTry(row.totalOutstanding),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  SpStatusBadge(
                    label: _buckets[row.bucket] ?? row.bucket,
                    tone: row.bucket == '60_plus'
                        ? SpTone.danger
                        : row.bucket == 'current'
                        ? SpTone.info
                        : SpTone.warning,
                  ),
                  if (row.planId != null)
                    const SpStatusBadge(
                      label: 'Taksit planı var',
                      tone: SpTone.info,
                    ),
                  if (row.caseId != null)
                    SpStatusBadge(
                      label:
                          'İcra: ${CaseItem.labelForStatus(row.caseStatus ?? '')}',
                      tone: SpTone.danger,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                row.periods
                    .map(
                      (p) => AppStrings.collectionsPeriodRemainingDebt(
                        DuesPeriodLifecycle.monthTitle(
                          p.period,
                          p.periodStatus,
                        ),
                        formatTry(p.outstanding),
                      ),
                    )
                    .join(' | '),
                style: muted,
              ),
              Text(
                'Gecikme tazminatı ${formatTry(row.accruedPenalty)} · '
                'Son hatırlatma: ${row.lastReminderOn == null ? 'yok' : _dayText(row.lastReminderOn!)}',
                style: muted,
              ),
              if (row.promise != null)
                Text(
                  'Ödeme sözü: ${formatTry(row.promise!.amount)} · ${_dayText(row.promise!.promisedOn)}',
                  style: muted,
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  testId(
                    'btn_collections_remind_${row.unitId}_${row.debtorType.toLowerCase()}',
                    OutlinedButton(
                      key: Key(
                        'btn_collections_remind_${row.unitId}_${row.debtorType.toLowerCase()}',
                      ),
                      onPressed: row.overdueOutstanding > Decimal.zero
                          ? () => _remind(row)
                          : null,
                      child: const Text('Hatırlat'),
                    ),
                  ),
                  testId(
                    'btn_collections_promise_${row.unitId}_${row.debtorType.toLowerCase()}',
                    OutlinedButton(
                      key: Key(
                        'btn_collections_promise_${row.unitId}_${row.debtorType.toLowerCase()}',
                      ),
                      onPressed: () => _promise(row),
                      child: const Text('Ödeme sözü'),
                    ),
                  ),
                  testId(
                    'btn_collections_plan_${row.unitId}_${row.debtorType.toLowerCase()}',
                    OutlinedButton(
                      key: Key(
                        'btn_collections_plan_${row.unitId}_${row.debtorType.toLowerCase()}',
                      ),
                      onPressed: row.planId == null ? () => _plan(row) : null,
                      child: const Text('Taksit planı'),
                    ),
                  ),
                  testId(
                    'btn_collections_legal_${row.unitId}_${row.debtorType.toLowerCase()}',
                    OutlinedButton(
                      key: Key(
                        'btn_collections_legal_${row.unitId}_${row.debtorType.toLowerCase()}',
                      ),
                      onPressed:
                          row.caseId != null ||
                              row.overdueOutstanding > Decimal.zero
                          ? () => _legal(row)
                          : null,
                      child: Text(
                        row.caseId == null
                            ? 'İcra sürecini aç'
                            : 'İcra sürecini yönet',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PromiseInput {
  final Decimal amount;
  final DateTime date;
  final String? note;
  const _PromiseInput(this.amount, this.date, this.note);
}

class _PromisePage extends StatefulWidget {
  final CollectionsDebtorRow row;
  const _PromisePage({required this.row});

  @override
  State<_PromisePage> createState() => _PromisePageState();
}

class _PromisePageState extends State<_PromisePage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amount = TextEditingController(
    text: formatTry(widget.row.totalOutstanding),
  );
  final _note = TextEditingController();
  late DateTime _date = DateTime.now().add(const Duration(days: 7));

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SpDialogPage(
      title:
          'Ödeme sözü · ${widget.row.unitLabel} · ${_debtorLabel(widget.row.debtorType)}',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.screenGutter),
        child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            testId(
              'field_promise_amount',
              SpMoneyFormField(
                controller: _amount,
                positive: true,
                decoration: const InputDecoration(
                  labelText: 'Söz verilen tutar',
                ),
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'btn_promise_date',
              OutlinedButton.icon(
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(
                  'Ödeme tarihi: ${_date.toIso8601String().substring(0, 10)}',
                ),
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (picked != null) setState(() => _date = picked);
                },
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Not (isteğe bağlı)',
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'btn_promise_submit',
              FilledButton(
                onPressed: () {
                  if (!_formKey.currentState!.validate()) return;
                  final amount = MoneyFormatter.tryParse(_amount.text);
                  if (amount == null) return;
                  final note = _note.text.trim();
                  Navigator.pop(
                    context,
                    _PromiseInput(amount, _date, note.isEmpty ? null : note),
                  );
                },
                child: const Text('Kaydet'),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _PlanInput {
  final int count;
  final DateTime firstDue;
  final String approvedBy;
  const _PlanInput(this.count, this.firstDue, this.approvedBy);
}

class _PlanPage extends StatefulWidget {
  final CollectionsDebtorRow row;
  const _PlanPage({required this.row});

  @override
  State<_PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<_PlanPage> {
  int _count = 3;
  late DateTime _firstDue = DateTime.now().add(const Duration(days: 7));
  final _approver = TextEditingController();

  @override
  void dispose() {
    _approver.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SpDialogPage(
      title:
          'Taksit planı · ${widget.row.unitLabel} · ${_debtorLabel(widget.row.debtorType)}',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.screenGutter),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.row.residentName} (${_debtorLabel(widget.row.debtorType)}) için açık borç '
            '${formatTry(widget.row.planOutstanding)} eşit taksitlere bölünür. '
            'Planı oluşturandan farklı ikinci bir yönetici onaylamalıdır.',
          ),
          const SizedBox(height: 12),
          testId(
            'field_plan_count',
            DropdownButtonFormField<int>(
              key: const Key('field_plan_count'),
              initialValue: _count,
              decoration: const InputDecoration(labelText: 'Taksit sayısı'),
              items: [
                for (var n = 2; n <= 12; n++)
                  DropdownMenuItem(value: n, child: Text('$n taksit')),
              ],
              onChanged: (v) => setState(() => _count = v ?? _count),
            ),
          ),
          const SizedBox(height: 12),
          testId(
            'btn_plan_first_due',
            OutlinedButton.icon(
              icon: const Icon(Icons.event_outlined, size: 18),
              label: Text(
                'İlk taksit: ${_firstDue.toIso8601String().substring(0, 10)}',
              ),
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _firstDue,
                  firstDate: DateTime.now(),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (picked != null) setState(() => _firstDue = picked);
              },
            ),
          ),
          const SizedBox(height: 12),
          testId(
            'field_plan_approver',
            TextField(
              key: const Key('field_plan_approver'),
              controller: _approver,
              decoration: const InputDecoration(
                labelText: 'Onaylayan yönetici (kullanıcı kimliği)',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(height: 12),
          testId(
            'btn_plan_submit',
            FilledButton(
              key: const Key('btn_plan_submit'),
              onPressed: _approver.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(
                      context,
                      _PlanInput(_count, _firstDue, _approver.text.trim()),
                    ),
              child: const Text('Planı oluştur'),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
