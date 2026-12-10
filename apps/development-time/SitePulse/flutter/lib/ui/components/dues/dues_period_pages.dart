import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../testing/test_id.dart';
import '../sp_dialog_pages.dart';

/// Close confirmation that shows what closing does and does not do: the live
/// period figures, plus the notice that unpaid dues carry forward.
class DuesClosePeriodPage extends StatefulWidget {
  const DuesClosePeriodPage({
    super.key,
    required this.period,
    required this.summary,
    required this.evaluations,
    required this.periodsToClose,
    this.earlierOpen = const [],
  });

  final DuesPeriodItem period;
  final DuesPeriodSummary? summary;
  final Map<String, CloseEvaluation?> evaluations;
  final List<DuesPeriodItem> periodsToClose;

  /// Earlier open months that are closed first, oldest first.
  final List<DuesPeriodItem> earlierOpen;

  @override
  State<DuesClosePeriodPage> createState() => _DuesClosePeriodPageState();
}

class _DuesClosePeriodPageState extends State<DuesClosePeriodPage> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _reasons = {};

  @override
  void initState() {
    super.initState();
    for (final period in widget.periodsToClose) {
      for (final check
          in widget.evaluations[period.id]?.checks ??
              const <CloseCheckResult>[]) {
        if (check.needsReason) {
          _reasons[_reasonKey(period.id, check.checkId)] =
              TextEditingController();
        }
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _reasons.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _checkMessage(String id) => switch (id) {
    'C1' => 'Ayın son günü geçmeden dönem kapatılamaz.',
    'C2' => 'Önceki dönemlerin tamamı kapalı olmalı.',
    'C3' => 'Aktif dairelerin bu ayki tahakkukları tamamlanmalı.',
    'C4' => 'Önceki dönemlerde bekleyen yeniden açma isteği olmamalı.',
    'C5' => 'Banka hareketleri eşleştirilmeli veya beklemeye alınmalı.',
    'C6' => 'Bu ayın ödemeleri dağıtılmalı.',
    'C7' => 'Bekleyen düzeltme veya feragat işlemi var.',
    'C8' => 'Onay bekleyen gider var.',
    'C9' => 'Açık itiraz var.',
    'C10' => 'Deneme mizanı dengede değil.',
    _ => id,
  };

  String _reasonKey(String periodId, String checkId) => '$periodId::$checkId';

  String _reasonFieldId(String periodId, String checkId) =>
      'period_close_reason_${periodId}_$checkId';

  List<AcceptedCloseWarning> _acceptedWarnings() => [
    for (final period in widget.periodsToClose)
      for (final check
          in widget.evaluations[period.id]?.checks ??
              const <CloseCheckResult>[])
        if (check.needsReason)
          AcceptedCloseWarning(
            periodId: period.id,
            checkId: check.checkId,
            reason: _reasons[_reasonKey(period.id, check.checkId)]!.text.trim(),
          ),
  ];

  bool _isDeferredEarlierMonthBlock(int periodIndex, CloseCheckResult check) =>
      periodIndex > 0 && check.checkId == 'C2' && check.isBlocked;

  bool _canClose() {
    for (var index = 0; index < widget.periodsToClose.length; index++) {
      final evaluation = widget.evaluations[widget.periodsToClose[index].id];
      if (evaluation == null ||
          evaluation.checks.any(
            (check) =>
                !_isDeferredEarlierMonthBlock(index, check) && check.isBlocked,
          )) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final figures = widget.summary;
    final evaluations = widget.evaluations;
    final blocked = !_canClose();
    return SpAlertPage(
      title: const Text('Aidat dönemini kapat'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${widget.period.periodName} dönemi kapatılsın mı?'),
          if (widget.earlierOpen.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            testId(
              'period_close_earlier_${widget.period.id}',
              Text(
                'Önceki açık dönemler de eskiden yeniye sırayla kapatılacak: '
                '${widget.earlierOpen.map((p) => p.periodName).join(', ')}.',
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          if (figures != null)
            testId(
              'period_close_summary_${widget.period.id}',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Tahakkuk: ${formatTry(figures.accrued)}'),
                  Text('Tahsil edilen: ${formatTry(figures.collected)}'),
                  Text('Kalan borç: ${formatTry(figures.outstanding)}'),
                  Text('Borcu olan daire sayısı: ${figures.unitsOwing}'),
                ],
              ),
            )
          else
            const Text('Dönem özeti şu an yüklenemedi.'),
          const SizedBox(height: AppSpacing.sm),
          testId(
            'period_close_notice_${widget.period.id}',
            const Text(
              'Ödenmemiş aidatlar sonraki döneme devredilir. Geç ödemeler '
              'kabul edilir ve açık ayda kaydedilir. Kapanış yalnızca bu '
              'dönemin raporunu sabitler.',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Kapatma kontrolleri',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          if (widget.periodsToClose.any(
            (period) => evaluations[period.id] == null,
          ))
            const Text(
              'Kontroller yüklenemedi. Dönem güvenli biçimde kapatılamaz.',
            )
          else
            Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (
                    var periodIndex = 0;
                    periodIndex < widget.periodsToClose.length;
                    periodIndex++
                  ) ...[
                    Text(
                      widget.periodsToClose[periodIndex].periodName,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    ...(evaluations[widget.periodsToClose[periodIndex].id]!
                            .checks)
                        .map((check) {
                          final deferred = _isDeferredEarlierMonthBlock(
                            periodIndex,
                            check,
                          );
                          final passed = check.status == 'PASSED' || deferred;
                          final color = passed
                              ? Theme.of(context).colorScheme.primary
                              : check.isBlocked
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.tertiary;
                          final reasonKey = _reasonKey(
                            widget.periodsToClose[periodIndex].id,
                            check.checkId,
                          );
                          final fieldId = _reasonFieldId(
                            widget.periodsToClose[periodIndex].id,
                            check.checkId,
                          );
                          return Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.sm,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${check.checkId} · ${_checkMessage(check.checkId)}${deferred ? ' (önceki ay kapatılınca yeniden kontrol edilir)' : ''}',
                                  style: TextStyle(color: color),
                                ),
                                if (check.needsReason)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: AppSpacing.xs,
                                    ),
                                    child: testId(
                                      fieldId,
                                      TextFormField(
                                        key: Key(fieldId),
                                        controller: _reasons[reasonKey],
                                        minLines: 1,
                                        maxLines: 3,
                                        decoration: InputDecoration(
                                          labelText:
                                              '${check.checkId} için kabul nedeni',
                                          border: const OutlineInputBorder(),
                                        ),
                                        validator: (value) =>
                                            value == null ||
                                                value.trim().runes.length < 5
                                            ? 'En az 5 karakter yazın.'
                                            : null,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }),
                  ],
                ],
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
        testId(
          'period_close_confirm_${widget.period.id}',
          ElevatedButton(
            key: Key('period_close_confirm_${widget.period.id}'),
            onPressed: blocked
                ? null
                : () {
                    if (_formKey.currentState?.validate() ?? false) {
                      Navigator.of(context).pop(_acceptedWarnings());
                    }
                  },
            child: Text(
              widget.earlierOpen.isEmpty ? 'Dönemi kapat' : 'Dönemleri kapat',
            ),
          ),
        ),
      ],
    );
  }
}

/// Owns the reason controller for the lifetime of the page route, so it is
/// disposed only after the exit transition finished. Disposing it from the
/// caller right after `pop` leaves the still-mounted `TextFormField` listening
/// to a disposed controller (`_dependents.isEmpty` assertion).
class DuesReopenReasonPage extends StatefulWidget {
  const DuesReopenReasonPage({super.key, required this.periodId});

  final String periodId;

  @override
  State<DuesReopenReasonPage> createState() => _DuesReopenReasonPageState();
}

class _DuesReopenReasonPageState extends State<DuesReopenReasonPage> {
  final _reasonController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SpAlertPage(
      title: const Text('Dönemi yeniden açma isteği'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            testId(
              'period_reopen_hint_${widget.periodId}',
              Text(
                key: Key('period_reopen_hint_${widget.periodId}'),
                'Geç ödemeler ve düzeltmeler için dönemi yeniden açmanız '
                'gerekmez; bunlar açık ayda kaydedilir. Yeniden açma yalnızca '
                'kapanmış dönemin kendisini değiştirmek içindir.',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            testId(
              'period_reopen_reason_${widget.periodId}',
              TextFormField(
                textInputAction: TextInputAction.newline,
                key: Key('period_reopen_reason_${widget.periodId}'),
                controller: _reasonController,
                autofocus: true,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'İstek nedeni',
                  border: OutlineInputBorder(),
                ),
                validator: (value) =>
                    value == null || value.trim().runes.length < 5
                    ? 'Lütfen en az 5 karakterlik bir neden yazın.'
                    : null,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
        testId(
          'period_reopen_submit_${widget.periodId}',
          ElevatedButton(
            onPressed: () {
              if (_formKey.currentState!.validate()) {
                Navigator.of(context).pop(_reasonController.text.trim());
              }
            },
            child: const Text('İstek gönder'),
          ),
        ),
      ],
    );
  }
}
