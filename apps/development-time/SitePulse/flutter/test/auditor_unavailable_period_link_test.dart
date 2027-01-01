import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/dues/auditor_closed_periods.dart';
import 'package:sitepulse/ui/navigation/sub_view.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';

class _Periods implements AccountantRepository {
  @override
  Future<List<DuesPeriodItem>> periods(String? siteId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // covers: SC-07-25-23, SC-07-25-30
  testWidgets('unavailable month links give the same message and clear the URL', (
    tester,
  ) async {
    final view = ValueNotifier<String?>('periods/7');
    addTearDown(view.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SubViewScope(
            view: view,
            child: AuditorClosedPeriods(periods: _Periods()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.auditorPeriodNotFound), findsOneWidget);
    expect(
      find.text(
        'Dönem bulunamadı veya bağlantının ait olduğu siteye erişim izniniz yok.',
      ),
      findsOneWidget,
    );
    expect(view.value, isNull);

    view.value = 'finding/8';
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.auditorPeriodNotFound), findsOneWidget);
    expect(view.value, isNull);
  });
}
