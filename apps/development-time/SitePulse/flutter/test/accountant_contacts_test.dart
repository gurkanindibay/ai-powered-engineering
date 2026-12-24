@Tags(['ui'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/accountant/accountant_contacts_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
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

void main() {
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
