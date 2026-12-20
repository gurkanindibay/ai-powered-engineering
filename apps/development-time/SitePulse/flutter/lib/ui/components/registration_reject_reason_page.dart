import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../testing/test_id.dart';
import 'sp_dialog_pages.dart';

/// Longest rejection reason the backend accepts.
const int kRegistrationRejectReasonMaxLength = 500;

/// Truncates input to [maxLength] Unicode scalar values, the unit the backend
/// counts. The stock formatter counts grapheme clusters, which lets an
/// emoji-heavy reason pass the client and fail server validation.
class RuneLengthLimitingFormatter extends TextInputFormatter {
  const RuneLengthLimitingFormatter(this.maxLength);

  final int maxLength;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.runes.length <= maxLength) return newValue;
    final kept = String.fromCharCodes(newValue.text.runes.take(maxLength));
    return TextEditingValue(
      text: kept,
      selection: TextSelection.collapsed(offset: kept.length),
    );
  }
}

/// Asks the manager why a registration request is rejected.
///
/// Pops the trimmed reason (empty when none was typed: the reason is optional)
/// on confirm and `null` on cancel. Owns its controller for the lifetime of the
/// route so it is disposed after the exit transition.
class RegistrationRejectReasonPage extends StatefulWidget {
  const RegistrationRejectReasonPage({
    super.key,
    required this.requestId,
    required this.applicantName,
  });

  final String requestId;
  final String applicantName;

  @override
  State<RegistrationRejectReasonPage> createState() =>
      _RegistrationRejectReasonPageState();
}

class _RegistrationRejectReasonPageState
    extends State<RegistrationRejectReasonPage> {
  final _reasonController = TextEditingController();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.requestId;
    return SpAlertPage(
      title: const Text('Başvuruyu reddet'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.applicantName} başvurusu reddedilecek. '
            'Red nedeni isteğe bağlıdır ve başvuru kaydıyla birlikte saklanır.',
          ),
          const SizedBox(height: AppSpacing.sm),
          testId(
            'reject_reason_input_$id',
            TextField(
              key: Key('reject_reason_input_$id'),
              controller: _reasonController,
              autofocus: true,
              maxLines: 3,
              inputFormatters: const [
                RuneLengthLimitingFormatter(kRegistrationRejectReasonMaxLength),
              ],
              buildCounter:
                  (
                    context, {
                    required currentLength,
                    required isFocused,
                    required maxLength,
                  }) => Text(
                    '${_reasonController.text.runes.length}/'
                    '$kRegistrationRejectReasonMaxLength',
                  ),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Red nedeni (isteğe bağlı)',
                border: OutlineInputBorder(),
              ),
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
          'reject_reason_confirm_$id',
          ElevatedButton(
            key: Key('reject_reason_confirm_$id'),
            onPressed: () =>
                Navigator.of(context).pop(_reasonController.text.trim()),
            child: const Text('Reddet'),
          ),
        ),
      ],
    );
  }
}
