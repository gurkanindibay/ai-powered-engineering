@Tags(['residents'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/unit_balances.dart';
import 'package:sitepulse/ui/residents/people_directory_page.dart';
import 'package:sitepulse/ui/residents/person_profile_page.dart';
import 'package:sitepulse_data/data/services/person_directory_api.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

const _person = PersonSummary(
  personId: 1,
  fullName: 'Ayşe Kiracı',
  email: 'ayse@example.com',
  phone: '0532 000 00 01',
  role: 'HOME_RESIDENT',
  ownedUnits: 0,
  occupiedUnits: 1,
  login: PersonLogin.active,
);

class _Api extends PersonDirectoryApi {
  @override
  Future<DirectoryPage> directory({
    String query = '',
    String? role,
    String? login,
    int page = 1,
    int pageSize = 25,
  }) async => DirectoryPage(
    items: const [_person],
    total: 1,
    page: 1,
    pageSize: pageSize,
  );

  @override
  Future<PersonProfile> profile(int personId) async => PersonProfile(
    person: _person,
    units: [
      PersonUnit(
        unitId: '5',
        block: 'A Blok',
        unitNo: 5,
        relation: 'TENANT',
        startDate: DateTime(2025),
        active: true,
      ),
    ],
  );
}

CollectionsDebtorRow _row(String role, int amount) =>
    CollectionsDebtorRow.fromJson({
      'unit_id': '5',
      'debtor_type': role,
      'total_outstanding': '$amount.00',
      'last_reminder_on': role == 'TENANT' ? '2026-12-25' : null,
    });

UnitBalances _balances() => UnitBalances(
  CollectionsWorkspaceData(
    asOfDate: '2026-12-25',
    rows: [_row('TENANT', 4797), _row('OWNER', 900)],
    totalOutstanding: Decimal.fromInt(5697),
  ),
);

void main() {
  test('a role sees only its own debt and today\'s reminder', () {
    final balances = _balances();
    expect(balances.forRelation('5', 'TENANT'), Decimal.fromInt(4797));
    expect(balances.forRelation('5', 'OWNER'), Decimal.fromInt(900));
    expect(balances.forRelation('5', 'MEMBER'), isNull);
    expect(balances.remindedToday('5', 'TENANT'), isTrue);
    expect(balances.remindedToday('5', 'OWNER'), isFalse);
  });

  // covers: SC-12-04-06
  testWidgets('the row and card show the flat and the tenant debt only', (
    tester,
  ) async {
    final owed = formatTry(Decimal.fromInt(4797));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PeopleDirectoryPage(
          api: _Api(),
          flatsOf: (_) => [
            (unitId: '5', label: 'A Blok D:5', relation: 'TENANT'),
          ],
          loadBalances: () async => _balances(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('A Blok D:5 · Borç $owed'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PersonProfilePage(
          personId: 1,
          api: _Api(),
          loadBalances: () async => _balances(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bakiye borcu: $owed'), findsOneWidget);
  });
}
