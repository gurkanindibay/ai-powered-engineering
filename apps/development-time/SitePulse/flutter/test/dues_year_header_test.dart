import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_year_header.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';

DuesPeriodItem _period(String id, int year, int month) => DuesPeriodItem(
  id: id,
  siteId: 's1',
  periodName: '$year-$month',
  dueDate: DateTime(year, month, 10),
  status: 'CLOSED',
);

FiscalYearOverview _year(int year, String state, Map<int, String> ids) =>
    FiscalYearOverview(
      year: year,
      state: state,
      closedMonthCount: ids.length,
      months: [
        for (var month = 1; month <= 12; month++)
          FiscalYearMonth(
            periodKey: '$year-${'$month'.padLeft(2, '0')}',
            periodId: ids[month],
            status: ids[month] == null ? null : 'CLOSED',
            reviewStatus: month == 11 ? 'REVIEWED' : null,
          ),
      ],
    );

void main() {
  // covers: SC-07-21-09
  test('each month is listed under its year, newest year first', () {
    final nov = _period('nov', 2026, 11);
    final feb = _period('feb', 2027, 2);
    final stray = _period('stray', 2024, 1);

    final grouped = groupPeriodsByYear(
      [feb, nov, stray],
      [
        _year(2027, 'OPEN', {2: 'feb'}),
        _year(2026, 'CLOSING', {11: 'nov'}),
      ],
    );

    expect(grouped.map((g) => g.year?.year), [2027, 2026, null]);
    expect(grouped.map((g) => g.periods.single.id), ['feb', 'nov', 'stray']);
    expect(groupPeriodsByYear([feb], const []).single.year, isNull);
  });

  // covers: SC-07-21-09
  testWidgets('a year names its state, next step, owner and 12 months', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DuesYearHeader(
              year: _year(2026, 'CLOSING', {11: 'nov'}),
              accountantCloses: true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Yıl sonu kapanışı'), findsOneWidget);
    expect(
      find.text('Sıradaki: Yıl sonu kapanışını yapın · Muhasebeci'),
      findsOneWidget,
    );
    for (var month = 1; month <= 12; month++) {
      final key = '2026-${'$month'.padLeft(2, '0')}';
      expect(find.byKey(Key('fiscal_year_month_$key')), findsOneWidget);
    }
    expect(find.text('Kas 2026 · Ay kapalı · incelendi'), findsOneWidget);
    expect(find.text('Oca 2026 · —'), findsOneWidget);
    // covers: SC-07-21-91
    final strip = [
      for (var month = 1; month <= 12; month++)
        tester.getTopLeft(
          find.byKey(Key('fiscal_year_month_2026-${'$month'.padLeft(2, '0')}')),
        ),
    ];
    for (var i = 1; i < strip.length; i++) {
      final (previous, next) = (strip[i - 1], strip[i]);
      expect(
        next.dy > previous.dy || (next.dy == previous.dy && next.dx > previous.dx),
        isTrue,
      );
    }
  });

  // covers: SC-07-21-09
  testWidgets('a finished year is toned like its closed months', (
    tester,
  ) async {
    for (final (state, tone) in [
      ('OPEN', SpTone.info),
      ('CLOSING', SpTone.warning),
      ('CLOSED', SpTone.success),
      ('AUDITED', SpTone.success),
      ('LOCKED', SpTone.success),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DuesYearHeader(
                year: _year(2026, state, const {}),
                accountantCloses: false,
              ),
            ),
          ),
        ),
      );

      // The year's badge comes first, before the month strip.
      final badge = tester.widget<SpStatusBadge>(
        find.byType(SpStatusBadge).first,
      );
      expect(badge.tone, tone, reason: state);
    }
  });
}
