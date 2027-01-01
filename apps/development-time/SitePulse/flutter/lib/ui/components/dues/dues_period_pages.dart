import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

import '../../../testing/test_id.dart';
import '../sp_dialog_pages.dart';

/// What the reopen request form returns: the reason, and whether the request
/// also covers the later closed months (RO-1, RC-7).
class DuesReopenChoice {
  const DuesReopenChoice({
    required this.reason,
    this.includeLaterMonths = false,
  });

  final String reason;
  final bool includeLaterMonths;
}

/// Owns the reason controller for the lifetime of the page route, so it is
/// disposed only after the exit transition finished. Disposing it from the
/// caller right after `pop` leaves the still-mounted `TextFormField` listening
/// to a disposed controller (`_dependents.isEmpty` assertion).
class DuesReopenReasonPage extends StatefulWidget {
  const DuesReopenReasonPage({
    super.key,
    required this.periodId,
    this.impact,
    this.periodName,
  });

  final String periodId;

  /// Names the month in the title.
  final String? periodName;

  /// RO-7 / RO-1 preview; null when it could not be loaded.
  final ReopenImpact? impact;

  @override
  State<DuesReopenReasonPage> createState() => _DuesReopenReasonPageState();
}

class _DuesReopenReasonPageState extends State<DuesReopenReasonPage> {
  static const _minimumReasonLength = 20;
  final _reasonController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  late bool _includeLaterMonths = widget.impact?.hasLaterClosedPeriods ?? false;

  // Match the server's trimmed Unicode character count.
  static int _trimmedLength(String value) => value.trim().runes.length;
  int get _reasonLength => _trimmedLength(_reasonController.text);

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  /// A month with later closed months can only be asked together with them
  /// (RC-7); until that is chosen the request is not sent.
  bool get _canSubmit =>
      !(widget.impact?.hasLaterClosedPeriods ?? false) || _includeLaterMonths;

  List<Widget> _impactSection() {
    final impact = widget.impact;
    if (impact == null) return const [];
    final id = widget.periodId;
    final months = impact.laterClosedPeriods.map((p) => p.periodKey).join(', ');
    final units = impact.affectedUnits.map((u) => u.unitNumber).join(', ');
    return [
      if (impact.hasLaterClosedPeriods) ...[
        const SizedBox(height: AppSpacing.sm),
        testId(
          'period_reopen_later_months_$id',
          SwitchListTile(
            key: Key('period_reopen_later_months_$id'),
            contentPadding: EdgeInsets.zero,
            value: _includeLaterMonths,
            onChanged: (value) => setState(() => _includeLaterMonths = value),
            title: Text(
              '${impact.periodKey} için önce $months yeniden açılmalı. '
              'İkisini tek talepte isteyebilirsiniz.',
            ),
            subtitle: const Text('Sonraki kapalı ayları da bu talebe ekle'),
          ),
        ),
      ],
      const SizedBox(height: AppSpacing.sm),
      testId(
        'period_reopen_impact_$id',
        Text(
          key: Key('period_reopen_impact_$id'),
          impact.affectedUnitCount == 0
              ? 'Gönderilmiş hesap özeti değişecek daire yok.'
              : 'Gönderilmiş hesap özeti değişebilecek daire sayısı: '
                    '${impact.affectedUnitCount} ($units).',
        ),
      ),
      if (impact.exceedsThreshold)
        testId(
          'period_reopen_impact_warning_$id',
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              key: Key('period_reopen_impact_warning_$id'),
              'Uyarı: ${impact.affectedUnitCount} daire, sitenin eşiğini '
              '(${impact.threshold}) aşıyor. En az 20 karakterlik bir neden '
              'yazın. Düzeltmeyi yeniden açmadan, önceki dönem düzeltmesi ile '
              'yapmayı da düşünebilirsiniz. İsteği yine de gönderebilirsiniz.',
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return SpAlertPage(
      title: Text(
        widget.periodName == null
            ? 'Dönemi yeniden açma isteği'
            : '${widget.periodName} · Dönemi yeniden açma isteği',
      ),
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
            ..._impactSection(),
            const SizedBox(height: AppSpacing.sm),
            testId(
              'period_reopen_reason_${widget.periodId}',
              TextFormField(
                textInputAction: TextInputAction.newline,
                key: Key('period_reopen_reason_${widget.periodId}'),
                controller: _reasonController,
                autofocus: true,
                maxLines: 3,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'İstek nedeni',
                  helperText: 'En az $_minimumReasonLength karakter',
                  counterText: '$_reasonLength karakter',
                  border: const OutlineInputBorder(),
                ),
                errorBuilder: (context, message) => testId(
                  'period_reopen_reason_error_${widget.periodId}',
                  Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                validator: (value) =>
                    value == null ||
                        _trimmedLength(value) < _minimumReasonLength
                    ? 'Lütfen en az $_minimumReasonLength karakterlik bir neden yazın.'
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
            onPressed: _canSubmit
                ? () {
                    if (_formKey.currentState!.validate()) {
                      Navigator.of(context).pop(
                        DuesReopenChoice(
                          reason: _reasonController.text.trim(),
                          includeLaterMonths: _includeLaterMonths,
                        ),
                      );
                    }
                  }
                : null,
            child: const Text('İstek gönder'),
          ),
        ),
      ],
    );
  }
}
