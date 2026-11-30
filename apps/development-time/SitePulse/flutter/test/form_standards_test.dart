import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/change_password_form.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';

void main() {
  testWidgets('change password form explains a mistake under the field while typing',
      (tester) async {
    final controller = DashboardController(startAuthenticated: false);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: ChangePasswordForm(controller: controller))),
    );

    await tester.enterText(find.byKey(const Key('change_password_new')), 'short');
    await tester.pump();
    expect(find.text('En az $kMinPasswordLength karakter girin.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('change_password_confirm')), 'other');
    await tester.pump();
    expect(find.text('Tekrar, yeni şifreyle aynı olmalı.'), findsOneWidget);
  });

  testWidgets('correcting the new password clears the mismatch under the repeat field',
      (tester) async {
    final controller = DashboardController(startAuthenticated: false);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: ChangePasswordForm(controller: controller))),
    );
    const mismatch = 'Tekrar, yeni şifreyle aynı olmalı.';

    await tester.enterText(find.byKey(const Key('change_password_new')), 'long-password-1');
    await tester.enterText(find.byKey(const Key('change_password_confirm')), 'long-password-2');
    await tester.pump();
    expect(find.text(mismatch), findsOneWidget);

    await tester.enterText(find.byKey(const Key('change_password_new')), 'long-password-2');
    await tester.pump();
    expect(find.text(mismatch), findsNothing);
  });

  testWidgets('Enter submits a single-line prompt only when the text is long enough',
      (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<String>(
                MaterialPageRoute(
                  builder: (_) => const SpTextPromptPage(
                    title: 'Gerekçe',
                    label: 'Gerekçe',
                    submitLabel: 'Kaydet',
                    minLength: 3,
                    maxLines: 1,
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'ab');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(SpTextPromptPage), findsOneWidget);

    await tester.showKeyboard(find.byType(TextFormField));
    await tester.enterText(find.byType(TextFormField), 'abcd');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(SpTextPromptPage), findsNothing);
    expect(result, 'abcd');
  });
}
