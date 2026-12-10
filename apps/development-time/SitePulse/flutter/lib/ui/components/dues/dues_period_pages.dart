import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../testing/test_id.dart';
import '../sp_dialog_pages.dart';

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
