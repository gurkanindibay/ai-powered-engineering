@Tags(['ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/accountant/accountant_contacts_page.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

class _Statements implements PaymentsPhase2Repository {
  String? lastUnitId;

  @override
  Future<ResidentStatement> statement(String unitId) async {
    lastUnitId = unitId;
    return ResidentStatement.fromJson({
      'unit_id': unitId,
      'debtors': const <Map<String, dynamic>>[],
      'receipts': const <Map<String, dynamic>>[],
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Residents implements ResidentsRepository {
  @override
  Future<List<HomeOwnerItem>> homeOwners(String siteId) async => [
    HomeOwnerItem.fromJson({
      'unit_id': '5',
      'site_id': siteId,
      'block': 'A',
      'unit_no': 5,
      'owner_full_name': 'Deniz Yılmaz',
      'email': '',
      'phone': '',
      'tenant_full_name': 'Ece Kaya',
      'tenant_phone': '+905551112233',
      'operational_dues_balance': '1250.50',
      'capital_dues_balance': '250.00',
      'created_at': '2026-01-01T00:00:00Z',
    }),
    HomeOwnerItem.fromJson({
      'unit_id': '7',
      'site_id': siteId,
      'block': 'A Blok',
      'unit_no': 7,
      'owner_full_name': '',
      'email': '',
      'phone': '',
      'operational_dues_balance': '0.00',
      'capital_dues_balance': '0.00',
      'created_at': '2026-01-01T00:00:00Z',
    }),
    HomeOwnerItem.fromJson({
      'unit_id': '12',
      'site_id': siteId,
      'block': 'B',
      'unit_no': 12,
      'owner_full_name': 'Çağrı Öztürk',
      'email': '',
      'phone': '',
      'operational_dues_balance': '0.00',
      'capital_dues_balance': '0.00',
      'created_at': '2026-01-01T00:00:00Z',
    }),
  ];

  ({String siteId, String reason, String? unitId})? lastContactRequest;

  @override
  Future<void> requestContactAccess({
    required String siteId,
    required String reason,
    String? unitId,
  }) async {
    lastContactRequest = (siteId: siteId, reason: reason, unitId: unitId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _buildPage() => MaterialApp(
  home: AccountantContactsPage(
    siteId: '13',
    siteName: 'Akasya',
    repository: _Residents(),
  ),
);

void main() {
  // covers: SC-07-16-07
  testWidgets('lists owners and tenants with the contacts the server sends', (
    tester,
  ) async {
    final statements = _Statements();
    await tester.pumpWidget(
      MaterialApp(
        home: AccountantContactsPage(
          siteId: '13',
          siteName: 'Akasya',
          repository: _Residents(),
          statementRepository: statements,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('A Blok D:5 · Deniz Yılmaz'), findsOneWidget);
    // The empty flat has a label but no role line.
    expect(find.text('A Blok D:7 · Kayıtlı kişi yok'), findsOneWidget);
    expect(find.text('B Blok D:12 · Çağrı Öztürk'), findsOneWidget);
    expect(find.text('Malik'), findsNWidgets(2));
    expect(find.text('Kiracı · +905551112233'), findsOneWidget);

    await tester.tap(find.text('A Blok D:5 · Deniz Yılmaz'));
    await tester.pumpAndSettle();
    expect(find.byType(ResidentStatementPage), findsOneWidget);
    expect(statements.lastUnitId, '5');
  });

  testWidgets('explains that the site manager grants contact permission', (
    tester,
  ) async {
    await tester.pumpWidget(_buildPage());
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Telefon ve e-posta yalnızca iletişim izniniz olduğunda görünür.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(AppStrings.accountantContactsPermissionNote),
      findsNothing,
    );
    await tester.tap(find.text('Daha fazla'));
    await tester.pumpAndSettle();
    expect(
      find.text(AppStrings.accountantContactsPermissionNote),
      findsOneWidget,
    );
    expect(
      find.textContaining('İletişim iznini site yöneticisi verir'),
      findsOneWidget,
    );
  });

  testWidgets('disables empty debt filters and resets an empty search', (
    tester,
  ) async {
    await tester.pumpWidget(_buildPage());
    await tester.pumpAndSettle();
    final search = find.byKey(const Key('accountant_contacts_search'));
    final debt = find.byKey(const Key('accountant_contacts_open_debt_filter'));
    await tester.enterText(search, 'Çağrı');
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(debt).onSelected, isNull);

    await tester.enterText(search, 'unknown');
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.accountantContactsNoMatches), findsOneWidget);
    await tester.tap(find.text(AppStrings.accountantContactsSearchClear).last);
    await tester.pumpAndSettle();
    expect(find.text('A Blok D:5 · Deniz Yılmaz'), findsOneWidget);
    expect(tester.widget<FilterChip>(debt).onSelected, isNotNull);

    await tester.tap(debt);
    await tester.pumpAndSettle();
    await tester.enterText(search, 'unknown');
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(debt).onSelected, isNotNull);
    await tester.tap(find.text('Tümünü göster'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(debt).selected, isFalse);
    expect(find.text('B Blok D:12 · Çağrı Öztürk'), findsOneWidget);
  });

  testWidgets('marks flats with open debt and filters by open debt', (
    tester,
  ) async {
    await tester.pumpWidget(_buildPage());
    await tester.pumpAndSettle();

    final expectedBadge =
        '${AppStrings.accountantContactsOpenDebtLabel}: ${formatTry(Decimal.parse('1500.50'))}';
    expect(find.text(expectedBadge), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('accountant_contacts_open_debt_filter')),
    );
    await tester.pumpAndSettle();

    expect(find.text('A Blok D:5 · Deniz Yılmaz'), findsOneWidget);
    expect(find.text('A Blok D:7 · Kayıtlı kişi yok'), findsNothing);
    expect(find.text('B Blok D:12 · Çağrı Öztürk'), findsNothing);
  });

  testWidgets('filters by flat or Turkish-folded person name and clears', (
    tester,
  ) async {
    await tester.pumpWidget(_buildPage());
    await tester.pumpAndSettle();

    final searchField = find.byKey(const Key('accountant_contacts_search'));

    // Turkish-folded search for "Çağrı Öztürk".
    await tester.enterText(searchField, 'cagri ozturk');
    await tester.pumpAndSettle();
    expect(find.text('B Blok D:12 · Çağrı Öztürk'), findsOneWidget);
    expect(find.text('A Blok D:5 · Deniz Yılmaz'), findsNothing);

    // Search by flat label.
    await tester.enterText(searchField, 'A Blok D:7');
    await tester.pumpAndSettle();
    expect(find.text('A Blok D:7 · Kayıtlı kişi yok'), findsOneWidget);
    expect(find.text('B Blok D:12 · Çağrı Öztürk'), findsNothing);

    // Search by Turkish-folded owner name matches both owner and tenant row.
    await tester.enterText(searchField, 'yilmaz');
    await tester.pumpAndSettle();
    expect(find.text('A Blok D:5 · Deniz Yılmaz'), findsOneWidget);
    expect(find.text('A Blok D:5 · Ece Kaya'), findsOneWidget);

    // No match state.
    await tester.enterText(searchField, 'bulunamayan');
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.accountantContactsNoMatches), findsOneWidget);

    // Clear restores all rows.
    await tester.tap(find.byKey(const Key('accountant_contacts_search_clear')));
    await tester.pumpAndSettle();
    expect(find.text('A Blok D:5 · Deniz Yılmaz'), findsOneWidget);
    expect(find.text('A Blok D:7 · Kayıtlı kişi yok'), findsOneWidget);
    expect(find.text('B Blok D:12 · Çağrı Öztürk'), findsOneWidget);
  });

  // covers: SC-07-16-08
  testWidgets('requests contact access in-app with reason validation', (
    tester,
  ) async {
    final residents = _Residents();
    await tester.pumpWidget(
      MaterialApp(
        home: AccountantContactsPage(
          siteId: '13',
          siteName: 'Akasya',
          repository: residents,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_request_contact_access')));
    await tester.pumpAndSettle();

    // Short reason is rejected inline without submitting.
    await tester.enterText(
      find.byKey(const Key('contact_access_reason_field')),
      'kısa',
    );
    await tester.tap(
      find.byKey(const Key('btn_submit_contact_access_request')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gerekçe en az 5 karakter olmalıdır.'), findsOneWidget);
    expect(residents.lastContactRequest, isNull);

    // Valid reason submits and notifies the accountant.
    await tester.enterText(
      find.byKey(const Key('contact_access_reason_field')),
      'Gecikmiş aidat takibi için iletişim gerekli',
    );
    await tester.tap(
      find.byKey(const Key('btn_submit_contact_access_request')),
    );
    await tester.pumpAndSettle();

    expect(residents.lastContactRequest?.siteId, '13');
    expect(
      residents.lastContactRequest?.reason,
      'Gecikmiş aidat takibi için iletişim gerekli',
    );
    expect(
      find.text('İletişim erişimi talebiniz site yöneticisine iletildi.'),
      findsOneWidget,
    );
  });
}
