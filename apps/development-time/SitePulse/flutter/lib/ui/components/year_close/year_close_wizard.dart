import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../testing/test_id.dart';
import '../app_fullscreen_page.dart';
import 'year_close_controller.dart';
import 'year_close_labels.dart';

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

  Future<void> _closeMonths() => _controller.closeRemainingMonths(
    [
      for (final open in _controller.openMonths)
        for (final check in open.checks)
          if (check.needsReason)
            AcceptedCloseWarning(
              periodId: open.month.periodId!,
              checkId: check.checkId,
              reason: _reason(_monthKey(open, check)).text.trim(),
            ),
    ],
    changeNote: _controller.reopenedMonths.isEmpty
        ? null
        : _changeNote.text.trim(),
  );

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
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _checkRow(String label, CloseCheckResult check) => Builder(
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      final color = check.isBlocked
          ? scheme.error
          : check.needsReason
          ? scheme.tertiary
          : scheme.primary;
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
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${check.checkId}: $label',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: check.isBlocked || check.needsReason
                    ? color
                    : scheme.onSurfaceVariant,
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
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: row,
        );
      }
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.error.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.error.withValues(alpha: 0.45)),
        ),
        child: row,
      );
    },
  );

  Widget _reasonField(String key, String label) => testId(
    'year_close_reason_$key',
    TextField(
      key: Key('year_close_reason_$key'),
      controller: _reason(key),
      decoration: InputDecoration(labelText: label),
      onChanged: (_) => setState(() {}),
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
      if (month.periodId == null)
        Text('${month.periodKey}: bu ay için dönem açılmamış.'),
    if (_controller.openMonths.isNotEmpty) ...[
      const SizedBox(height: 16),
      _heading(context, 'Kalan aylar'),
      for (var i = 0; i < _controller.openMonths.length; i++) ..._openMonth(i),
      if (_controller.reopenedMonths.isNotEmpty)
        testId(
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
            ),
            onChanged: (_) => setState(() {}),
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
            ? '${open.month.periodKey}: engel var, dönem ekranından giderin.'
            : '${open.month.periodKey}: kapatılacak.',
      ),
      for (final check in open.checks)
        if (check.isBlocked && !(index > 0 && check.checkId == 'C2'))
          _checkRow(check.message, check),
      for (final check in open.checks)
        if (check.needsReason)
          _reasonField(
            _monthKey(open, check),
            '${open.month.periodKey} ${check.checkId} gerekçesi',
          ),
    ];
  }

  List<Widget> _figures(BuildContext context, FiscalYearSnapshot figures) => [
    Text('Gelir: ${formatTry(figures.totalIncome)}'),
    Text('Gider: ${formatTry(figures.totalExpense)}'),
    Text('Yedek akçe: ${formatTry(figures.reserveBalance)}'),
    Text(
      'Borçlu daire: ${figures.debtors.length} · '
      'Toplam borç: ${formatTry(figures.totalDebt)}',
    ),
    for (final debtor in figures.debtors.take(10))
      Text(
        '${debtor.unitLabel}: ${formatTry(debtor.balance)} · '
        '${debtor.daysOverdue} gün',
      ),
    if (figures.debtors.length > 10)
      Text('ve ${figures.debtors.length - 10} daire daha'),
  ];

  List<Widget> _preview(BuildContext context) => [
    _heading(context, '2. Yıl sonu özeti · Denetim için taslak'),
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
    for (final check in _controller.yearWarnings) ...[
      _checkRow(yearCheckText(check), check),
      _reasonField(check.checkId, '${check.checkId} gerekçesi'),
    ],
    _next(
      'year_close_to_confirm',
      'Devam',
      _yearReasonsWritten ? () => _go(_Step.confirm) : null,
    ),
  ];

  List<Widget> _confirm(BuildContext context) => [
    _heading(context, '4. Onay'),
    Text('${widget.year} kapanacak ve denetime gönderilecek.'),
    _next('year_close_confirm', 'Yılı kapat', _closeYear),
  ];

  List<Widget> _result(BuildContext context) => [
    _heading(context, '5. Sonuç'),
    testId(
      'year_close_result',
      Text('${widget.year} hesapları denetime hazır.'),
    ),
    const Text('Denetçiye ve yöneticiye bildirim gönderildi.'),
    if (_controller.result != null) ..._figures(context, _controller.result!),
    _next('year_close_done', 'Tamam', () => Navigator.pop(context, true)),
  ];
}
