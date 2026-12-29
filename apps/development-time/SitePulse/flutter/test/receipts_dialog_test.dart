@Tags(['ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse/ui/dashboard/dialogs/receipt_dialogs.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/capital_projects_repository.dart';
import 'package:sitepulse_domain/domain/repositories/past_unit_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

class _PastUnits extends Fake implements PastUnitRepository {
  _PastUnits(this.units);
  final List<PastUnit> units;

  @override
  Future<List<PastUnit>> pastUnits() async => units;
}

class _Statements extends Fake implements PaymentsPhase2Repository {
  _Statements(this.receipts);
  final List<StatementReceipt> receipts;

  @override
  Future<ResidentStatement> statement(String unitId) async => ResidentStatement(
    unitId: unitId,
    unitLabel: 'A Blok D:4',
    asOf: DateTime(2026, 12, 29),
    debtors: const [],
    receipts: receipts,
  );
}

class _Reconciliation extends Fake implements ReconciliationRepository {}

class _Residents extends Fake implements ResidentsRepository {}

class _Payments extends Fake implements PaymentsRepository {}

class _CapitalProjects extends Fake implements CapitalProjectsRepository {}

Never _unused() => throw UnimplementedError();

AccountTransactionItem _paid(String id, String title, String? receiptNumber) =>
    AccountTransactionItem(
      id: id,
      title: title,
      subtitle: 'Eylül 2026',
      amount: Decimal.parse('1400.00'),
      date: '15.09.2026',
      isCredit: true,
      receiptNumber: receiptNumber,
    );

void main() {
  // covers: SC-09-04-08
  testWidgets(
    'Dekontlar lists payments with a receipt and leaves out advance offsets',
    (tester) async {
      final controller = DashboardController(startAuthenticated: true)
        ..setAccountTransactionsForTesting([
          _paid('TAH-2026-000001', 'Kart ile Aidat Ödemesi', 'TAH-2026-000001'),
          _paid('TXN-ADV-OFFSET-b-1', 'Avans ile Aidat Tahsili', null),
        ]);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showReceiptsDialog(context, controller),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Kart ile Aidat Ödemesi'), findsOneWidget);
      expect(find.text('Avans ile Aidat Tahsili'), findsNothing);
    },
  );

  // covers: SC-08-04-09
  testWidgets(
    'moved-out tenant tapping Tümü on home sees past-unit receipts and Geçmiş dairelerim link',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final receipt = StatementReceipt(
        receiptNumber: 'TAH-2026-000001',
        receiptType: 'COLLECTION',
        issuedAt: DateTime(2026, 11, 10),
        payerRole: 'TENANT',
        paymentChannel: 'CARD',
        totalAmount: Decimal.parse('1250.50'),
        reversed: false,
        periods: const ['2026-11'],
      );
      RepositoryRegistry.register(
        person: _unused,
        personDirectory: _unused,
        paymentsPhase2: () => _Statements([receipt]),
        paymentsPhase3: _unused,
        payments: _Payments.new,
        authSecurity: _unused,
        capitalProjects: _CapitalProjects.new,
        reconciliation: _Reconciliation.new,
        residents: _Residents.new,
        pastUnits: () =>
            _PastUnits(const [PastUnit(unitId: '4', unitLabel: 'A Blok D:4')]),
      );
      addTearDown(resetDataRepositoriesForTest);

      final controller = DashboardController(
        startAuthenticated: false,
        isTestMode: true,
      );
      addTearDown(controller.dispose);
      controller.loginAs(role: UserRole.homeResident);
      controller.setActiveUnitForTesting(ApartmentUnit.empty);

      await tester.pumpWidget(
        MaterialApp(home: DashboardScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Tümü'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tümü'));
      await tester.pumpAndSettle();

      expect(
        find.text('Henüz onaylanmış bir ödeme dekontu bulunmuyor.'),
        findsNothing,
      );
      expect(find.text('Geçmiş dairelerim'), findsOneWidget);
      expect(find.text('A Blok D:4'), findsOneWidget);
      expect(find.textContaining('TAH-2026-000001'), findsOneWidget);
      expect(find.byKey(const Key('receipts_past_unit_4')), findsOneWidget);

      await tester.tap(find.byKey(const Key('receipts_past_unit_4')));
      await tester.pumpAndSettle();

      expect(find.text('Hesap Ekstresi'), findsOneWidget);
      expect(find.textContaining('TAH-2026-000001'), findsOneWidget);
    },
  );

  // covers: SC-08-04-09
  testWidgets(
    'moved-out tenant with past unit but no receipts sees Geçmiş dairelerim pointer',
    (tester) async {
      final controller = DashboardController(
        startAuthenticated: false,
        isTestMode: true,
      );
      addTearDown(controller.dispose);
      controller.loginAs(role: UserRole.homeResident);
      controller.setActiveUnitForTesting(ApartmentUnit.empty);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showReceiptsDialog(
                context,
                controller,
                pastUnitRepository: _PastUnits(const [
                  PastUnit(unitId: '4', unitLabel: 'A Blok D:4'),
                ]),
                statementRepository: _Statements(const []),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(
        find.text('Henüz onaylanmış bir ödeme dekontu bulunmuyor.'),
        findsNothing,
      );
      expect(find.text('Geçmiş dairelerim'), findsOneWidget);
      expect(find.text('A Blok D:4'), findsOneWidget);
    },
  );

  testWidgets(
    'resident with no active unit and no past units sees empty receipts message',
    (tester) async {
      final controller = DashboardController(
        startAuthenticated: false,
        isTestMode: true,
      );
      addTearDown(controller.dispose);
      controller.loginAs(role: UserRole.homeResident);
      controller.setActiveUnitForTesting(ApartmentUnit.empty);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showReceiptsDialog(
                context,
                controller,
                pastUnitRepository: _PastUnits(const []),
                statementRepository: _Statements(const []),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(
        find.text('Henüz onaylanmış bir ödeme dekontu bulunmuyor.'),
        findsOneWidget,
      );
      expect(find.text('Geçmiş dairelerim'), findsNothing);
    },
  );

  testWidgets(
    'showSingleReceiptDetailDialog omits Blok D:0 when activeUnit.id is empty',
    (tester) async {
      final controller = DashboardController(
        startAuthenticated: false,
        isTestMode: true,
      );
      addTearDown(controller.dispose);
      controller.loginAs(role: UserRole.homeResident);
      controller.setActiveUnitForTesting(
        const ApartmentUnit(
          id: '',
          siteId: 'site-1',
          siteName: 'Çınar Sitesi',
          block: '',
          unitNo: 0,
          floor: 0,
          landShare: 0,
          ownerName: '',
          tenantName: '',
        ),
      );

      final tx = _paid(
        'TAH-2026-000001',
        'Kart ile Aidat Ödemesi',
        'TAH-2026-000001',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showSingleReceiptDetailDialog(context, controller, tx),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Çınar Sitesi'), findsOneWidget);
      expect(find.textContaining('D:0'), findsNothing);
    },
  );
}
