@Tags(['ui'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/accountant/accountant_contacts_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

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
      'created_at': '2026-01-01T00:00:00Z',
    }),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Statements implements PaymentsPhase2Repository {
  final requested = <String>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #statement) {
      requested.add(invocation.positionalArguments.first as String);
      return Future<Never>.error('offline');
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  // covers: SC-07-16-07
  testWidgets('a flat row opens that flat\'s statement', (tester) async {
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

    await tester.tap(find.byKey(const Key('accountant_flat_5_Malik')));
    await tester.pumpAndSettle();

    expect(statements.requested, ['5']);
  });

  testWidgets('lists owners and tenants with the contacts the server sends', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AccountantContactsPage(
          siteId: '13',
          siteName: 'Akasya',
          repository: _Residents(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('A Blok D:5 · Deniz Yılmaz'), findsOneWidget);
    // The empty flat has a label but no role line.
    expect(find.text('A Blok D:7 · Kayıtlı kişi yok'), findsOneWidget);
    expect(find.text('Malik'), findsOneWidget);
    expect(find.text('Kiracı · +905551112233'), findsOneWidget);
  });
}
