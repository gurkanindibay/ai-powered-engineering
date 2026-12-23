@Tags(['ui'])
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/dashboard/dialogs/provisioning_dialogs.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  // covers: SC-04-05-03
  testWidgets(
    'approval gives manual sharing instructions and copies the password',
    (tester) async {
      const credentials = ApprovalSuccessInfo(
        fullName: 'Test Applicant',
        flatDesc: 'A/1',
        email: 'applicant@example.test',
        temporaryPassword: 'SP-SAKIN-Test',
      );
      final clipboardWrites = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardWrites.add(call.arguments);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showApprovalSuccessDialog(context, credentials),
                child: const Text('Show approval'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Show approval'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Geçici şifre SMS veya e-posta ile gönderilmedi. '
          'Şifreyi kopyalayıp başvuru sahibiyle paylaşın.',
        ),
        findsOneWidget,
      );
      expect(find.text(credentials.temporaryPassword), findsOneWidget);
      expect(clipboardWrites, isEmpty);

      await tester.tap(find.byKey(const Key('btn_copy_approval_password')));
      await tester.pump();

      expect(clipboardWrites, [
        {'text': credentials.temporaryPassword},
      ]);
    },
  );
}
