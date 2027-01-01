import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';

import '../../../testing/test_id.dart';
import '../sp_dialog_pages.dart';
import 'billing_period_close_controller.dart';
import 'closing_pack_download.dart';
import 'month_check_labels.dart';
import 'closure_wizard_widgets.dart';

/// What the wizard shows once the close request has returned.
class CloseWizardResult {
  const CloseWizardResult.closed(this.message)
    : succeeded = true,
      alternativeLabel = null;

  const CloseWizardResult.failed(this.message, {this.alternativeLabel})
    : succeeded = false;

  final bool succeeded;
  final String message;

  /// Label of the allowed alternative of a refused close (RC-1–RC-10).
  final String? alternativeLabel;
}

typedef CloseSubmit = Future<CloseWizardResult> Function(
  List<AcceptedCloseWarning> warnings,
  String? changeNote,
);

/// The data the close entry points need from the screen that hosts them.
class CloseWizardHost {
  const CloseWizardHost({
    required this.loadSummary,
    required this.loadPeriods,
    required this.loadOverview,
  });

  final Future<DuesPeriodSummary?> Function(String periodId) loadSummary;
  final Future<void> Function() loadPeriods;
  final Future<void> Function() loadOverview;
}

/// Loads the checks and figures of [period] and of every earlier open month,
/// then runs the month close wizard (UX-4). Every entry point uses this, so the
/// dashboard and the period list close months the same way.
Future<bool> launchCloseWizard(
  BuildContext context, {
  required CloseWizardHost host,
  required BillingPeriodCloseController closeController,
  required DuesPeriodItem period,
  List<DuesPeriodItem> earlierOpen = const [],
  ValueChanged<bool>? onBusy,
}) async {
  final periodsToClose = [...earlierOpen, period];
  final summaries = <String, DuesPeriodSummary?>{};
  final evaluations = <String, CloseEvaluation?>{};
  onBusy?.call(true);
  var simpleMode = false;
  try {
    await Future.wait([
      closeController.loadSiteMode().then(
        (mode) => simpleMode = mode?.isSimple ?? false,
      ),
      for (final item in periodsToClose) ...[
        host.loadSummary(item.id).then((value) => summaries[item.id] = value),
        closeController
            .evaluateClose(item.id)
            .then((value) => evaluations[item.id] = value),
      ],
    ]);
  } finally {
    onBusy?.call(false);
  }
  final previousSnapshots = <String, PeriodSnapshot>{};
  for (final item in periodsToClose) {
    if (item.periodStatus != DuesPeriodStatus.reopened) continue;
    try {
      final snapshots = await closeController.repository
          .billingPeriodSnapshots(item.id);
      if (snapshots.isNotEmpty) previousSnapshots[item.id] = snapshots.last;
    } catch (_) {
      // The difference line is optional when the old snapshot cannot be read.
    }
  }
  if (!context.mounted) return false;

  var closed = false;
  Future<CloseWizardResult> submit(
    List<AcceptedCloseWarning> warnings,
    String? changeNote,
  ) async {
    onBusy?.call(true);
    try {
      final bool succeeded;
      var conflict = false;
      if (earlierOpen.isEmpty) {
        succeeded = await closeController.closePeriod(
          period.id,
          acceptedWarnings: warnings,
          changeNote: changeNote,
        );
      } else {
        final result = await closeController.closeThrough(
          period.id,
          acceptedWarnings: warnings,
          changeNote: changeNote,
        );
        succeeded = result == CloseThroughResult.success;
        conflict = result == CloseThroughResult.conflict;
      }
      // Earlier months may have closed even when a later month fails.
      if (succeeded || earlierOpen.isNotEmpty) {
        await host.loadPeriods();
        await host.loadOverview();
      }
      if (succeeded) {
        closed = true;
        return CloseWizardResult.closed(
          earlierOpen.isEmpty
              ? '${period.periodName} dönemi kapatıldı.'
              : '${period.periodName} ve önceki açık dönemler kapatıldı.',
        );
      }
      final code = closeController.lastRefusalCode;
      if (code != null) {
        final refusal = PeriodRefusalCatalogue.forCode(
          code,
          period: period.periodName,
        );
        return CloseWizardResult.failed(
          refusal.messageTr,
          alternativeLabel: code == PeriodRefusalCode.rc10
              ? refusal.alternativeLabelTr
              : 'Tekrar dene',
        );
      }
      return CloseWizardResult.failed(
        conflict
            ? 'Bazı dönemler kapanmış olabilir. Yeni uyarıları incelemek için kapatma ekranını yeniden açın.'
            : 'Aidat dönemi kapatılamadı. Lütfen yeniden deneyin.',
      );
    } finally {
      onBusy?.call(false);
    }
  }

  final retry = await showSpPage<bool>(
    context: context,
    builder: (_) => DuesCloseWizardPage(
      period: period,
      periodsToClose: periodsToClose,
      summaries: summaries,
      evaluations: evaluations,
      previousSnapshots: previousSnapshots,
      onClose: submit,
      onDownloadPack: (context, item) => unawaited(
        downloadClosingPack(
          context,
          repository: closeController.repository,
          periodId: item.id,
          periodName: item.periodName,
        ),
      ),
      simpleMode: simpleMode,
    ),
  );
  if (retry != true || !context.mounted) return closed;
  return launchCloseWizard(
    context,
    host: host,
    closeController: closeController,
    period: period,
    earlierOpen: earlierOpen,
    onBusy: onBusy,
  );
}

enum _WizardStep { review, warnings, confirm, result }

/// Month close wizard: checklist and preview, warning reasons, confirmation and
/// result. A month with no warning skips the reasons step.
class DuesCloseWizardPage extends StatefulWidget {
  const DuesCloseWizardPage({
    super.key,
    required this.period,
    required this.periodsToClose,
    required this.summaries,
    required this.evaluations,
    this.previousSnapshots = const {},
    required this.onClose,
    this.onDownloadPack,
    this.simpleMode = false,
  });

  /// Simple mode lists only failing and warning checks (SM-4).
  final bool simpleMode;

  final DuesPeriodItem period;

  /// Oldest first; ends with [period].
  final List<DuesPeriodItem> periodsToClose;
  final Map<String, DuesPeriodSummary?> summaries;
  final Map<String, CloseEvaluation?> evaluations;
  final Map<String, PeriodSnapshot> previousSnapshots;
  final CloseSubmit onClose;

  /// Downloads the closing pack of a month this wizard closed.
  final void Function(BuildContext context, DuesPeriodItem period)?
  onDownloadPack;

  @override
  State<DuesCloseWizardPage> createState() => _DuesCloseWizardPageState();
}

class _DuesCloseWizardPageState extends State<DuesCloseWizardPage> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _reasons = {};
  final _changeNote = TextEditingController();
  _WizardStep _step = _WizardStep.review;
  CloseWizardResult? _result;
  bool _submitting = false;

  /// Periods whose passed checks are shown (standard mode).
  final Set<String> _expanded = {};

  String get _id => widget.period.id;

  @override
  void initState() {
    super.initState();
    for (final (period, check) in _warnings) {
      _reasons[_reasonKey(period.id, check.checkId)] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final controller in _reasons.values) {
      controller.dispose();
    }
    _changeNote.dispose();
    super.dispose();
  }

  List<CloseCheckResult> _checks(DuesPeriodItem period) =>
      widget.evaluations[period.id]?.checks ?? const [];

  List<(DuesPeriodItem, CloseCheckResult)> get _warnings => [
    for (final period in widget.periodsToClose)
      for (final check in _checks(period))
        if (check.needsReason) (period, check),
  ];

  String _reasonKey(String periodId, String checkId) => '$periodId::$checkId';

  /// T6: a reopened month needs a "what changed" note before it closes again.
  List<String> get _reopenedMonths => [
    for (final period in widget.periodsToClose)
      if (period.periodStatus == DuesPeriodStatus.reopened) period.periodName,
  ];

  bool get _needsChangeNote => _reopenedMonths.isNotEmpty;

  bool get _hasInputStep => _reasons.isNotEmpty || _needsChangeNote;

  List<AcceptedCloseWarning> _acceptedWarnings() => [
    for (final (period, check) in _warnings)
      AcceptedCloseWarning(
        periodId: period.id,
        checkId: check.checkId,
        reason: _reasons[_reasonKey(period.id, check.checkId)]!.text.trim(),
      ),
  ];

  /// The C2 block of a later month clears once the earlier month is closed.
  bool _isDeferred(DuesPeriodItem period, CloseCheckResult check) =>
      period.id != widget.periodsToClose.first.id &&
      check.checkId == 'C2' &&
      check.isBlocked;

  bool get _blocked => widget.periodsToClose.any(
    (period) =>
        widget.evaluations[period.id] == null ||
        _checks(period)
            .any((check) => check.isBlocked && !_isDeferred(period, check)),
  );

  void _next() {
    if (_step == _WizardStep.warnings &&
        !(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    setState(() {
      _step = _step == _WizardStep.review && _hasInputStep
          ? _WizardStep.warnings
          : _WizardStep.confirm;
    });
  }

  void _back() {
    setState(() {
      _step = _step == _WizardStep.confirm && _hasInputStep
          ? _WizardStep.warnings
          : _WizardStep.review;
    });
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    final note = _changeNote.text.trim();
    final result = await widget.onClose(
      _acceptedWarnings(),
      _needsChangeNote ? note : null,
    );
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _result = result;
      _step = _WizardStep.result;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SpAlertPage(
      title: Text(switch (_step) {
        _WizardStep.review => 'Aidat dönemini kapat · Kontroller',
        _WizardStep.warnings => 'Aidat dönemini kapat · Uyarılar',
        _WizardStep.confirm => 'Aidat dönemini kapat · Onay',
        _WizardStep.result => 'Aidat dönemini kapat · Sonuç',
      }),
      content: switch (_step) {
        _WizardStep.review => _review(context),
        _WizardStep.warnings => _warningReasons(context),
        _WizardStep.confirm => _confirmation(context),
        _WizardStep.result => _outcome(context),
      },
      actions: _actions(context),
    );
  }

  Widget _column(List<Widget> children) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: children,
  );

  Widget _earlierNotice() {
    final earlier = widget.periodsToClose
        .take(widget.periodsToClose.length - 1)
        .map((period) => period.periodName)
        .join(', ');
    return testId(
      'period_close_earlier_$_id',
      Text(
        'Önceki açık dönemler de eskiden yeniye sırayla kapatılacak: $earlier.',
      ),
    );
  }

  Widget _figures(BuildContext context, DuesPeriodItem period) {
    final figures = widget.summaries[period.id];
    if (figures == null) {
      return Text(
        'Dönem özeti şu an yüklenemedi.',
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: AppColors.textSecondary(context)),
      );
    }
    return testId(
      'period_close_summary_${period.id}',
      ClosureSummaryCard(
        child: _column([
          Text('Tahakkuk: ${formatTry(figures.accrued)}'),
          const SizedBox(height: AppSpacing.xs),
          Text('Tahsil edilen: ${formatTry(figures.collected)}'),
          const SizedBox(height: AppSpacing.xs),
          Text('Kalan borç: ${formatTry(figures.outstanding)}'),
          const SizedBox(height: AppSpacing.xs),
          Text('Borcu olan daire sayısı: ${figures.unitsOwing}'),
          if (widget.previousSnapshots[period.id] case final previous?) ...[
            const SizedBox(height: AppSpacing.xs),
            testId(
              'period_close_version_diff_${period.id}',
              Text(
                'v${previous.version} → v${previous.version + 1}: '
                'Tahakkuk ${formatTry(previous.accrued)} → ${formatTry(figures.accrued)} '
                '(fark ${formatTry(figures.accrued - previous.accrued)}) · '
                'Tahsil ${formatTry(previous.collected)} → ${formatTry(figures.collected)} · '
                'Açık ${formatTry(previous.outstanding)} → ${formatTry(figures.outstanding)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ]),
      ),
    );
  }

  /// Failing and warning checks, then a summary of passed and deferred checks
  /// that only standard mode can open.
  List<Widget> _checklist(BuildContext context, DuesPeriodItem period) {
    final checks = _checks(period);
    final passedOrDeferred = [
      for (final check in checks)
        if (check.status == 'PASSED' || _isDeferred(period, check)) check,
    ];
    final passedCount = passedOrDeferred
        .where((check) => check.status == 'PASSED')
        .length;
    final deferredCount = passedOrDeferred.length - passedCount;
    final open = _expanded.contains(period.id);
    final summary = deferredCount == 0
        ? '$passedCount kontrol geçti.'
        : '$passedCount/${checks.length} kontrol geçti · '
              '$deferredCount kontrol önceki aya bağlı';
    void toggle() => setState(() {
      if (!_expanded.remove(period.id)) _expanded.add(period.id);
    });
    return [
      for (final check in checks)
        if (check.status != 'PASSED' && !_isDeferred(period, check))
          _check(context, period, check),
      if (passedOrDeferred.isNotEmpty)
        testId(
          'period_close_passed_${period.id}',
          widget.simpleMode
              ? Text(summary, key: Key('period_close_passed_${period.id}'))
              : TextButton.icon(
                  key: Key('period_close_passed_${period.id}'),
                  onPressed: toggle,
                  icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                  label: Text(summary),
                ),
          label: summary,
          button: !widget.simpleMode,
          onTap: widget.simpleMode ? null : toggle,
        ),
      if (open && !widget.simpleMode)
        for (final check in passedOrDeferred) _check(context, period, check),
    ];
  }

  Widget _check(
    BuildContext context,
    DuesPeriodItem period,
    CloseCheckResult check,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final deferred = _isDeferred(period, check);
    final passed = check.status == 'PASSED';
    final color = deferred
        ? AppColors.textSecondary(context)
        : passed
        ? SpTone.success.foreground(context)
        : check.isBlocked
        ? scheme.error
        : SpTone.warning.foreground(context);
    final icon = deferred
        ? Icons.schedule
        : passed
        ? Icons.check_circle_outline
        : check.isBlocked
        ? Icons.block
        : Icons.warning_amber_rounded;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            deferred
                ? '${monthCheckWording(check.checkId).$2} (önceki ay kapatılınca yeniden kontrol edilir)'
                : passed
                ? monthCheckWording(check.checkId).$1
                : monthCheckWording(check.checkId).$2,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: passed ? AppColors.textSecondary(context) : color,
              fontWeight: check.isBlocked && !deferred
                  ? FontWeight.w600
                  : FontWeight.normal,
            ),
          ),
        ),
      ],
    );
    if (deferred || !check.isBlocked) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
        child: row,
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.chip),
        border: Border.all(color: scheme.error.withValues(alpha: 0.45)),
      ),
      child: row,
    );
  }

  Widget _review(BuildContext context) {
    final titles = Theme.of(context).textTheme.titleSmall
        ?.copyWith(fontWeight: FontWeight.w600);
    return _column([
      Text('${widget.period.periodName} dönemi kapatılsın mı?'),
      if (widget.periodsToClose.length > 1) ...[
        const SizedBox(height: AppSpacing.sm),
        _earlierNotice(),
      ],
      if (widget.periodsToClose.any(
        (period) => widget.evaluations[period.id] == null,
      )) ...[
        const SizedBox(height: AppSpacing.sm),
        const Text(
          'Kontroller yüklenemedi. Dönem güvenli biçimde kapatılamaz.',
        ),
      ],
      for (final period in widget.periodsToClose) ...[
        const SizedBox(height: AppSpacing.md),
        Text(period.periodName, style: titles),
        const SizedBox(height: AppSpacing.xs),
        _figures(context, period),
        const SizedBox(height: AppSpacing.sm),
        ..._checklist(context, period),
      ],
    ]);
  }

  Widget _warningReasons(BuildContext context) {
    return Form(
      key: _formKey,
      child: _column([
        if (_needsChangeNote) ...[
          Text(
            'Yeniden açılan: ${_reopenedMonths.join(', ')}. Revize kapanış '
            'paketine eklenecek "ne değişti" notunu yazın.',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.textSecondary(context)),
          ),
          const SizedBox(height: AppSpacing.xs),
          testId(
            'period_close_change_note_$_id',
            TextFormField(
              key: Key('period_close_change_note_$_id'),
              controller: _changeNote,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Ne değişti?',
                border: OutlineInputBorder(),
              ),
              validator: (value) => isValidChangeNote(value)
                  ? null
                  : 'En az $minChangeNoteLength karakter yazın.',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (_reasons.isNotEmpty)
          Text(
            'Her uyarı için kabul nedenini yazın. Nedenler kapanış paketine '
            'eklenir.',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.textSecondary(context)),
          ),
        for (final (period, check) in _warnings) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            '${period.periodName} · ${monthCheckWording(check.checkId).$2}',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: AppSpacing.xs),
          testId(
            'period_close_reason_${period.id}_${check.checkId}',
            TextFormField(
              key: Key('period_close_reason_${period.id}_${check.checkId}'),
              controller: _reasons[_reasonKey(period.id, check.checkId)],
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: 'Kabul nedeni',
                border: const OutlineInputBorder(),
              ),
              validator: (value) =>
                  value == null || value.trim().runes.length < 5
                  ? 'En az 5 karakter yazın.'
                  : null,
            ),
          ),
        ],
      ]),
    );
  }

  Widget _confirmation(BuildContext context) {
    final accepted = _acceptedWarnings();
    return ClosureSummaryCard(
      child: _column([
        Text(
          'Kapatılacak: '
          '${widget.periodsToClose.map((p) => p.periodName).join(', ')}',
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        for (final period in widget.periodsToClose) ...[
          const SizedBox(height: AppSpacing.md),
          if (widget.periodsToClose.length > 1) ...[
            Text(
              period.periodName,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          _figures(context, period),
        ],
        if (accepted.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          for (final warning in accepted)
            Text(
              '${monthCheckWording(warning.checkId).$2} Gerekçe: ${warning.reason}',
            ),
        ],
        if (_needsChangeNote) ...[
          const SizedBox(height: AppSpacing.sm),
          Text('Ne değişti · ${_changeNote.text.trim()}'),
        ],
        const Divider(height: AppSpacing.lg),
        testId(
          'period_close_notice_$_id',
          Text(
            '• Ödenmemiş aidatlar sonraki döneme devredilir.\n'
            '• Geç ödemeler kabul edilir ve açık ayda kaydedilir.\n'
            '• Kapanış yalnızca bu dönemin raporunu sabitler.\n'
            '• Yeniden açma için gerekçeli istek ve onay gerekir.\n'
            '• Daha yeni kapalı dönemler, koşullar uygunsa aynı istekle birlikte yeniden açılır.\n'
            '• Kilitli mali yıllar yeniden açılamaz.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.textSecondary(context)),
          ),
        ),
      ]),
    );
  }

  Widget _outcome(BuildContext context) {
    final result = _result!;
    final tone = result.succeeded ? SpTone.success : SpTone.danger;
    final banner = testId(
      'period_close_result_$_id',
      ClosureOutcomeBanner(
        key: Key('period_close_result_$_id'),
        tone: tone,
        icon: result.succeeded ? Icons.check_circle : Icons.error_outline,
        child: Text(result.message),
      ),
      label: result.message,
    );
    final download = widget.onDownloadPack;
    if (!result.succeeded || download == null) return banner;
    return _column([
      banner,
      const SizedBox(height: AppSpacing.md),
      const Text('Sonraki adım: kapanış paketini indirin.'),
      for (final period in widget.periodsToClose) ...[
        const SizedBox(height: AppSpacing.sm),
        _button(
          'period_close_pack_${period.id}',
          '${period.periodName} kapanış paketi (PDF)',
          () => download(context, period),
          primary: false,
        ),
      ],
    ]);
  }

  Widget _button(
    String id,
    String label,
    VoidCallback? onPressed, {
    bool primary = true,
  }) => testId(
    id,
    primary
        ? FilledButton(key: Key(id), onPressed: onPressed, child: Text(label))
        : TextButton(key: Key(id), onPressed: onPressed, child: Text(label)),
    label: label,
    button: true,
    enabled: onPressed != null,
    onTap: onPressed,
  );

  List<Widget> _actions(BuildContext context) {
    final cancel = TextButton(
      onPressed: () => Navigator.of(context).pop(),
      child: const Text('Vazgeç'),
    );
    final back = _button(
      'period_close_back_$_id',
      'Geri',
      _submitting ? null : _back,
      primary: false,
    );
    final next = _button(
      'period_close_next_$_id',
      'Devam',
      _blocked ? null : _next,
    );
    return switch (_step) {
      _WizardStep.review => [cancel, next],
      _WizardStep.warnings => [back, next],
      _WizardStep.confirm => [
        back,
        _button(
          'period_close_confirm_$_id',
          widget.periodsToClose.length > 1 ? 'Dönemleri kapat' : 'Dönemi kapat',
          _submitting ? null : _submit,
        ),
      ],
      _WizardStep.result => [
        if (_result!.alternativeLabel case final label?)
          _button(
            'period_close_retry_$_id',
            label,
            () => Navigator.of(context).pop(true),
            primary: false,
          ),
        _button(
          'period_close_done_$_id',
          'Tamam',
          () => Navigator.of(context).pop(),
        ),
      ],
    };
  }
}
