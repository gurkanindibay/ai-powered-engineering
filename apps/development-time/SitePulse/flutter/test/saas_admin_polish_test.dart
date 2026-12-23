import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';

void main() {
  for (final width in [400.0, 1280.0]) {
    testWidgets('confirmation actions fit the layout at width $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.reset);
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await AppFullscreenPage.pushConfirmation(
              context: context,
              title: 'Siteyi Sil',
              message: 'Emin misiniz?',
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final confirm = find.byKey(const Key('btn_confirmation_confirm'));
      if (width >= 600) {
        expect(tester.getSize(confirm).width, lessThan(260));
        expect(tester.getCenter(confirm).dy, lessThan(500));
      } else {
        expect(tester.getCenter(confirm).dy, greaterThan(700));
      }
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });
  }

  test('concurrent initial loads of the site list share one request', () async {
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    final first = controller.loadSaasSites();
    expect(identical(first, controller.loadSaasSites()), isTrue);
    await first;
    expect(identical(first, controller.loadSaasSites()), isFalse);
  });
}
