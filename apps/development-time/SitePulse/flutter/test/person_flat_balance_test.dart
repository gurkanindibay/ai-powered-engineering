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

const _buyer = PersonSummary(
  personId: 2,
  fullName: 'Bora Alıcı',
  email: 'buyer@example.com',
  phone: '0532 000 00 02',
  role: 'HOME_OWNER',
  ownedUnits: 1,
  occupiedUnits: 0,
  login: PersonLogin.active,
);

const _formerOwner = PersonSummary(
  personId: 1,
  fullName: 'Selin Satıcı',
  email: 'seller@example.com',
  phone: '0532 000 00 03',
  role: 'HOME_OWNER',
  ownedUnits: 0,
  occupiedUnits: 0,
  login: PersonLogin.active,
);

class _SaleApi extends PersonDirectoryApi {
  @override
  Future<DirectoryPage> directory({
    String query = '',
    String? role,
    String? login,
    int page = 1,
    int pageSize = 25,
  }) async => DirectoryPage(
    items: const [_buyer, _formerOwner],
    total: 2,
    page: 1,
    pageSize: pageSize,
  );

  @override
  Future<PersonProfile> profile(int personId) async {
    final buyer = personId == _buyer.personId;
    return PersonProfile(
      person: buyer ? _buyer : _formerOwner,
      units: [
        PersonUnit(
          unitId: '4',
          block: 'A Blok',
          unitNo: 4,
          relation: 'OWNER',
          startDate: DateTime(2025),
          endDate: buyer ? null : DateTime(2026, 12, 1),
          active: buyer,
        ),
      ],
    );
  }
}

UnitBalances _saleBalances() => UnitBalances(
  CollectionsWorkspaceData(
    asOfDate: '2026-12-31',
    rows: [
      CollectionsDebtorRow.fromJson({
        'unit_id': '4',
        'unit_label': 'A Blok D:4',
        'debtor_type': 'OWNER',
        'total_outstanding': '11513.50',
        'person_balances': [
          {'person_id': 1, 'total_outstanding': '10913.50'},
          {'person_id': 2, 'total_outstanding': '600.00'},
        ],
      }),
    ],
    totalOutstanding: Decimal.parse('11513.50'),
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

  test('a sold flat attributes each person\'s debt separately', () {
    final balances = _saleBalances();
    expect(balances.forPerson('4', 2, 'OWNER'), Decimal.parse('600'));
    expect(
      balances.forPerson('4', 1, 'OWNER', active: false),
      Decimal.parse('10913.50'),
    );
    expect(balances.forPerson('4', 3, 'OWNER', active: false), isNull);
    expect(balances.forRelation('4', 'OWNER'), Decimal.parse('11513.50'));
    final units = balances.outstandingUnitsForPerson(1);
    expect(units.single.debtorTypes, ['OWNER']);
  });

  test('a role without a breakdown falls back to its role total', () {
    final balances = UnitBalances(
      CollectionsWorkspaceData(
        asOfDate: '2026-12-31',
        rows: [
          CollectionsDebtorRow.fromJson({
            'unit_id': '4',
            'debtor_type': 'OWNER',
            'total_outstanding': '100.00',
            'person_balances': [
              {'person_id': 2, 'total_outstanding': '100.00'},
            ],
          }),
          CollectionsDebtorRow.fromJson({
            'unit_id': '4',
            'debtor_type': 'TENANT',
            'total_outstanding': '50.00',
          }),
        ],
        totalOutstanding: Decimal.parse('150.00'),
      ),
    );
    expect(balances.forPerson('4', 2, 'OCCUPANT_OWNER'), Decimal.parse('150'));
    expect(balances.forPerson('4', 9, 'OCCUPANT_OWNER'), Decimal.parse('50'));
    expect(balances.forPerson('4', 9, 'OCCUPANT_OWNER', active: false), isNull);
  });

  // covers: SC-12-04-07
  testWidgets('sale debt stays with the seller in the list and both cards', (
    tester,
  ) async {
    final buyerOwed = formatTry(Decimal.parse('600'));
    final sellerOwed = formatTry(Decimal.parse('10913.50'));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PeopleDirectoryPage(
          api: _SaleApi(),
          flatsOf: (personId) => personId == _buyer.personId
              ? [(unitId: '4', label: 'A Blok D:4', relation: 'OWNER')]
              : const [],
          loadBalances: () async => _saleBalances(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('A Blok D:4 · Borç $buyerOwed'), findsOneWidget);
    expect(
      find.textContaining('A Blok D:4 (eski malik) · Borç $sellerOwed'),
      findsOneWidget,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PersonProfilePage(
          key: const ValueKey('seller-profile'),
          personId: _formerOwner.personId,
          api: _SaleApi(),
          loadBalances: () async => _saleBalances(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bakiye borcu: $sellerOwed'), findsOneWidget);
    expect(find.text('Bakiye borcu: $buyerOwed'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PersonProfilePage(
          key: const ValueKey('buyer-profile'),
          personId: _buyer.personId,
          api: _SaleApi(),
          loadBalances: () async => _saleBalances(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bakiye borcu: $buyerOwed'), findsOneWidget);
    expect(find.text('Bakiye borcu: $sellerOwed'), findsNothing);
  });
}
