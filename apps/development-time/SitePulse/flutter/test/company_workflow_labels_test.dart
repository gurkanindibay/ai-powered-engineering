@Tags(['finance', 'ui'])
library;

import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/finance_operations/company_workflow.dart';
import 'package:sitepulse/ui/features/finance_operations/finance_workflow.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';

class _CompanyRepository extends Fake implements FinanceOperationsRepository {
  @override
  Future<List<FinanceRecord>> companies() async => [
    {'id': 44, 'name': 'Yönetim şirketi'},
  ];

  @override
  Future<FinanceRecord> companySummary(int id) async => {
    'company': {'id': id, 'name': 'Yönetim şirketi'},
    'sites': <FinanceRecord>[
      {'site_id': '9', 'site_name': 'Kardelen', 'monthly_fee': '100', 'vat_rate': '20', 'units': 4},
    ],
    'total_receivables': '0',
    'total_monthly_fees': '0',
  };

  @override
  Future<FinanceRecord> companyOptions() async => {
    'users': [
      {'id': 'u-1', 'full_name': 'Ayşe Yılmaz', 'email': 'ayse@example.test'},
    ],
    'bound_site_ids': <String>[],
  };

  @override
  Future<List<FinanceRecord>> companyMembers(int id) async => [];

  @override
  Future<List<FinanceRecord>> feeInvoices(int id) async => [];
}

Future<void> _tap(WidgetTester tester, String id) async {
  final target = find.byKey(Key(id));
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('company form uses neutral wording while a request is running', (tester) async {
    final pending = Completer<void>();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showFinanceForm(
          context, title: 'Bağla', fields: const [], submitLabel: 'Bağla',
          save: (_) => pending.future,
        ),
        child: const Text('Open'),
      ),
    ))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('finance_ops_save')));
    await tester.pump();
    expect(find.text('İşleniyor…'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('finance_ops_save'))).onPressed, isNull);
    pending.complete();
    await tester.pumpAndSettle();
  });

  // covers: SC-11-13-20
  testWidgets(
    'company forms distinguish saving, linking, adding and previewing',
    (tester) async {
      final site = TenantSiteItem(
        id: '9',
        name: 'Kardelen',
        city: 'İstanbul',
        address: '',
        status: 'ACTIVE',
        planType: 'STANDARD',
        totalUnits: 4,
        monthlyCollectionVolume: Decimal.zero,
        adminName: '',
        adminEmail: '',
        adminPhone: '',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showCompanies(context, _CompanyRepository(), [site]),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await _tap(tester, 'finance_ops_create_company');
      expect(find.text('Kaydet'), findsOneWidget);
      await _tap(tester, 'finance_ops_cancel');
      await _tap(tester, 'finance_ops_company_44');
      await _tap(tester, 'finance_ops_attach_site');
      expect(find.text('Bağla'), findsOneWidget);
      await _tap(tester, 'finance_ops_cancel');
      await _tap(tester, 'finance_ops_add_member');
      expect(find.text('Ekle'), findsOneWidget);
      await _tap(tester, 'finance_ops_cancel');
      await _tap(tester, 'finance_ops_issue_fees');
      expect(find.text('Önizle'), findsOneWidget);
      await _tap(tester, 'finance_ops_cancel');
      await _tap(tester, 'finance_ops_site_9');
      await _tap(tester, 'finance_ops_edit_fee');
      expect(find.text('Kaydet'), findsOneWidget);
    },
  );
}
