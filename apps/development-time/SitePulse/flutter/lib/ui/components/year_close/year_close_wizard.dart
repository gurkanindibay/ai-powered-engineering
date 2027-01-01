import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../testing/test_id.dart';
import '../app_fullscreen_page.dart';
import '../dues/closure_wizard_widgets.dart';
import 'year_close_controller.dart';
import '../dues/month_check_labels.dart';
import 'year_close_labels.dart';

const int _overdueDangerDays = 30;

enum _Step { checks, preview, warnings, confirm, result }

/// Year close wizard (UX-9, Y2). Pops `true` once the year is closed.
class YearCloseWizard extends StatefulWidget {
  const YearCloseWizard({
    super.key,
    required this.year,
    required this.repository,
    required this.periods,
  });

  final int year;
  final FiscalYearRepository repository;
  final PaymentsPhase3Repository periods;

  @override
  State<YearCloseWizard> createState() => _YearCloseWizardState();
}

class _YearCloseWizardState extends State<YearCloseWizard> {
  late final YearCloseController _controller;
  final Map<String, TextEditingController> _reasons = {};
  List<String> _submittedMonthReasons = const [];
  String? _submittedChangeNote;
  _Step _step = _Step.checks;

  @override
  void initState() {
    super.initState();
    _controller = YearCloseController(
      year: widget.year,
      repository: widget.repository,
      periods: widget.periods,
    )..load();
  }

  @override
  void dispose() {
    _controller.dispose();
    for (final field in _reasons.values) {
      field.dispose();
    }
    _changeNote.dispose();
    super.dispose();
  }

  final _changeNote = TextEditingController();

  bool get _changeNoteWritten =>
      _controller.reopenedMonths.isEmpty || isValidChangeNote(_changeNote.text);

  TextEditingController _reason(String key) =>
      _reasons.putIfAbsent(key, TextEditingController.new);

  bool _written(String key) => _reason(key).text.trim().isNotEmpty;

  String _monthKey(OpenMonth open, CloseCheckResult check) =>
      '${open.month.periodKey}_${check.checkId}';

  bool get _monthReasonsWritten => _controller.openMonths.every(
    (open) => open.checks
        .where((check) => check.needsReason)
        .every((check) => _written(_monthKey(open, check))),
  );

  bool get _yearReasonsWritten =>
      _controller.yearWarnings.every((check) => _written(check.checkId));

  Future<void> _closeMonths() async {
    final monthReasons = [
      for (final open in _controller.openMonths)
        for (final check in open.checks)
          if (check.needsReason)
            '${periodKeyLabel(open.month.periodKey)} · '
                '${monthCheckWording(check.checkId).$2} '
                'Gerekçe: ${_reason(_monthKey(open, check)).text.trim()}',
    ];
    final note = _controller.reopenedMonths.isEmpty
        ? null
        : _changeNote.text.trim();
    await _controller.closeRemainingMonths([
      for (final open in _controller.openMonths)
        for (final check in open.checks)
          if (check.needsReason)
            AcceptedCloseWarning(
              periodId: open.month.periodId!,
              checkId: check.checkId,
              reason: _reason(_monthKey(open, check)).text.trim(),
            ),
    ], changeNote: note);
    if (mounted && _controller.error == null) {
      setState(() {
        _submittedMonthReasons = monthReasons;
        _submittedChangeNote = note;
      });
    }
  }

  Future<void> _closeYear() async {
    await _controller.closeYear({
      for (final check in _controller.yearWarnings)
        check.checkId: _reason(check.checkId).text.trim(),
    });
    if (mounted && _controller.error == null) {
      setState(() => _step = _Step.result);
    }
  }

  void _go(_Step step) => setState(() => _step = step);

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Yıl sonu kapanışı',
    subtitle: '${widget.year} mali yılı',
    child: ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        if (_controller.loading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (_controller.yearChecks == null) {
          return Column(
            children: [
              Text(_controller.error ?? 'Yıl sonu bilgileri yüklenemedi.'),
              TextButton(
                onPressed: _controller.load,
                child: const Text('Tekrar dene'),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_controller.error != null && _step != _Step.result) ...[
              testId('year_close_error', Text(_controller.error!)),
              const SizedBox(height: 8),
            ],
            ...switch (_step) {
              _Step.checks => _checks(context),
              _Step.preview => _preview(context),
              _Step.warnings => _warnings(context),
              _Step.confirm => _confirm(context),
              _Step.result => _result(context),
            },
          ],
        );
      },
    ),
  );

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w600),
    ),
  );

  Widget _checkRow(String label, CloseCheckResult check) => Builder(
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      final color = check.isBlocked
          ? scheme.error
          : check.needsReason
          ? SpTone.warning.foreground(context)
          : SpTone.success.foreground(context);
      final icon = check.isBlocked
          ? Icons.block
          : check.needsReason
          ? Icons.warning_amber_rounded
          : Icons.check_circle_outline;
      final semanticLabel = check.isBlocked
          ? 'Engel'
          : check.needsReason
          ? 'Uyarı'
          : 'Geçti';
      final row = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color, semanticLabel: semanticLabel),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: check.isBlocked || check.needsReason
                    ? color
                    : AppColors.textSecondary(context),
                fontWeight: check.isBlocked
                    ? FontWeight.w600
                    : FontWeight.normal,
              ),
            ),
          ),
        ],
      );
      if (!check.isBlocked) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: row,
        );
      }
      return Container(
        margin: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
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
    },
  );

  Widget _reasonField(String key, String label) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.sm),
    child: testId(
      'year_close_reason_$key',
      TextField(
        key: Key('year_close_reason_$key'),
        controller: _reason(key),
        minLines: 1,
        maxLines: 3,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
    ),
  );

  Widget _next(String id, String label, VoidCallback? onPressed) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: testId(
      id,
      FilledButton(
        key: Key(id),
        onPressed: _controller.busy ? null : onPressed,
        child: Text(label),
      ),
    ),
  );

  List<Widget> _checks(BuildContext context) => [
    _heading(context, '1. Kontroller'),
    for (final check in _controller.yearChecks!.checks)
      _checkRow(yearCheckText(check), check),
    for (final month in _controller.overview!.months)
      if (month.periodId == null && !month.beforeStart)
        Text('${periodKeyLabel(month.periodKey)}: bu ay için dönem açılmamış.'),
    if (_controller.openMonths.isNotEmpty) ...[
      const SizedBox(height: 16),
      _heading(context, 'Kalan aylar'),
      for (var i = 0; i < _controller.openMonths.length; i++) ..._openMonth(i),
      if (_controller.reopenedMonths.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.sm),
          child: testId(
            'year_close_change_note',
            TextField(
              key: const Key('year_close_change_note'),
              controller: _changeNote,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText:
                    'Ne değişti? (${_controller.reopenedMonths.join(', ')})',
                helperText:
                    'Yeniden açılan aylar için en az $minChangeNoteLength '
                    'karakter yazın.',
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
      _next(
        'year_close_close_months',
        'Kalan ayları şimdi kapat',
        _controller.monthsClosable && _monthReasonsWritten && _changeNoteWritten
            ? _closeMonths
            : null,
      ),
    ],
    _next(
      'year_close_to_preview',
      'Devam',
      _controller.yearBlocked ? null : () => _go(_Step.preview),
    ),
  ];

  List<Widget> _openMonth(int index) {
    final open = _controller.openMonths[index];
    return [
      Text(
        _controller.monthBlocked(index)
            ? '${periodKeyLabel(open.month.periodKey)}: engel var, dönem ekranından giderin.'
            : '${periodKeyLabel(open.month.periodKey)}: kapatılacak.',
      ),
      for (final check in open.checks)
        if (check.isBlocked && !(index > 0 && check.checkId == 'C2'))
          _checkRow(monthCheckWording(check.checkId).$2, check),
      for (final check in open.checks)
        if (check.needsReason) ...[
          _checkRow(monthCheckWording(check.checkId).$2, check),
          _reasonField(
            _monthKey(open, check),
            '${periodKeyLabel(open.month.periodKey)} · Kabul nedeni',
          ),
        ],
    ];
  }

  Widget _figureRow(
    BuildContext context, {
    required String label,
    required String value,
    required SpTone tone,
  }) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(
                color: AppColors.textSecondary(context),
              ),
            ),
          ),
          Text(
            value,
            textAlign: TextAlign.end,
            style: text.titleSmall?.copyWith(
              color: tone.foreground(context),
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _figures(BuildContext context, FiscalYearSnapshot figures) {
    final text = Theme.of(context).textTheme;
    final debtTone = figures.totalDebt > Decimal.zero
        ? SpTone.warning
        : SpTone.success;
    return [
      testId(
        'year_close_financial_card',
        ClosureSummaryCard(
          child: Column(
            key: const Key('year_close_financial_card'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Mali özet',
                style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: AppSpacing.xs),
              _figureRow(
                context,
                label: 'Gelir',
                value: formatTry(figures.totalIncome),
                tone: SpTone.success,
              ),
              _figureRow(
                context,
                label: 'Gider',
                value: formatTry(figures.totalExpense),
                tone: SpTone.danger,
              ),
              _figureRow(
                context,
                label: 'Yedek akçe',
                value: formatTry(figures.reserveBalance),
                tone: SpTone.info,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      testId(
        'year_close_debtors_card',
        ClosureSummaryCard(
          child: Column(
            key: const Key('year_close_debtors_card'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Borçlu daire',
                          style: text.labelMedium?.copyWith(
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${figures.debtors.length}',
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'Toplam borç',
                        style: text.labelMedium?.copyWith(
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        formatTry(figures.totalDebt),
                        textAlign: TextAlign.end,
                        style: text.titleSmall?.copyWith(
                          color: debtTone.foreground(context),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (figures.debtors.isEmpty) ...[
                const Divider(height: AppSpacing.lg),
                Text(
                  'Borçlu daire bulunmuyor.',
                  style: text.bodyMedium?.copyWith(
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ] else ...[
                const Divider(height: AppSpacing.lg),
                for (final debtor in figures.debtors.take(10))
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xs,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            debtor.unitLabel,
                            style: text.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        SpStatusBadge(
                          label: '${debtor.daysOverdue} gün',
                          tone: debtor.daysOverdue > _overdueDangerDays
                              ? SpTone.danger
                              : SpTone.warning,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          formatTry(debtor.balance),
                          textAlign: TextAlign.end,
                          style: text.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (figures.debtors.length > 10) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    've ${figures.debtors.length - 10} daire daha',
                    style: text.bodySmall?.copyWith(
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _preview(BuildContext context) => [
    _heading(context, '2. Yıl sonu özeti · Genel kurul kararına kadar taslak'),
    ..._figures(context, _controller.preview!),
    _next(
      'year_close_to_warnings',
      'Devam',
      () => _go(
        _controller.yearWarnings.isEmpty ? _Step.confirm : _Step.warnings,
      ),
    ),
  ];

  List<Widget> _warnings(BuildContext context) => [
    _heading(context, '3. Uyarılar'),
    Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text(
        'Her uyarı için kabul nedenini yazın. Nedenler yıl sonu kapanış '
        'paketine eklenir.',
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: AppColors.textSecondary(context)),
      ),
    ),
    for (final check in _controller.yearWarnings) ...[
      _checkRow(yearCheckText(check), check),
      _reasonField(check.checkId, 'Kabul nedeni'),
    ],
    _next(
      'year_close_to_confirm',
      'Devam',
      _yearReasonsWritten ? () => _go(_Step.confirm) : null,
    ),
  ];

  List<Widget> _confirm(BuildContext context) {
    final yearReasons = [
      for (final check in _controller.yearWarnings)
        '${yearCheckWording(check.checkId).$2} '
            'Gerekçe: ${_reason(check.checkId).text.trim()}',
    ];
    final hasNotes =
        _submittedMonthReasons.isNotEmpty ||
        yearReasons.isNotEmpty ||
        (_submittedChangeNote?.isNotEmpty ?? false);
    return [
      _heading(context, '4. Onay'),
      ClosureSummaryCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.year} kapanacak ve denetime gönderilecek.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (hasNotes) ...[
              const Divider(height: AppSpacing.lg),
              for (final line in _submittedMonthReasons)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Text(
                    line,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textSecondary(context)),
                  ),
                ),
              if (_submittedChangeNote case final note? when note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Text(
                    'Ne değişti · $note',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textSecondary(context)),
                  ),
                ),
              for (final line in yearReasons)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Text(
                    line,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textSecondary(context)),
                  ),
                ),
            ],
          ],
        ),
      ),
      _next('year_close_confirm', 'Yılı kapat', _closeYear),
    ];
  }

  List<Widget> _result(BuildContext context) {
    return [
      _heading(context, '5. Sonuç'),
      ClosureOutcomeBanner(
        tone: SpTone.success,
        icon: Icons.check_circle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            testId(
              'year_close_result',
              Text(
                '${widget.year} hesapları denetime hazır.',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Denetçiye ve yöneticiye bildirim gönderildi.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textSecondary(context)),
            ),
          ],
        ),
      ),
      if (_controller.result != null) ...[
        const SizedBox(height: AppSpacing.md),
        ..._figures(context, _controller.result!),
      ],
      _next('year_close_done', 'Tamam', () => Navigator.pop(context, true)),
    ];
  }
}
