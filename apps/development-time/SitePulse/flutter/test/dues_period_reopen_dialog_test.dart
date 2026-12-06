import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_period_matrix.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

class _PeriodsController extends DashboardController {
  _PeriodsController(this._periods) : super(startAuthenticated: true);

  final List<DuesPeriodItem> _periods;

  @override
  List<DuesPeriodItem> get duesPeriods => _periods;
}

void main() {
  // covers: SC-07-12-08
  testWidgets(
    'when the reopen reason is submitted then the dialog closes without a '
    'disposed-controller assertion',
    (tester) async {
      final controller = _PeriodsController([
        DuesPeriodItem(
          id: 'p1',
          siteId: 's1',
          periodName: 'Eylül 2026',
          dueDate: DateTime(2026, 9, 30),
          status: 'CLOSED',
        ),
      ]);
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DuesPeriodMatrix(controller: controller)),
        ),
      );

      await tester.tap(find.byKey(const Key('period_action_reopen_p1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('period_reopen_reason_p1')),
        'Hatalı tahakkuk düzeltilecek',
      );
      await tester.tap(find.text('İstek gönder'));
      // Step through the page exit transition; the bug asserted here.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('period_reopen_reason_p1')), findsNothing);
    },
  );
}
