@Tags(['finance'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/hero_balance_card.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/l10n/joint_liability_strings.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';

class _FakeStatementRepo implements PaymentsPhase2Repository {
  final ResidentStatement _statement;
  _FakeStatementRepo(this._statement);

  @override
  Future<ResidentStatement> statement(String unitId) async => _statement;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DuesLiability _ownerDues() => DuesLiability(
  id: 'own-1',
  unitId: 'u-1',
  period: 'Kasım 2026',
  principalAmount: Decimal.parse('1000.00'),
  delayPenalty: Decimal.zero,
  totalAmount: Decimal.parse('1000.00'),
  dueDate: DateTime(2026, 11, 15),
  status: DebtStatus.pending,
);

void main() {
  testWidgets('HeroBalanceCard shows joint liability prominently when > 0', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HeroBalanceCard(
              dues: _ownerDues(),
              siteName: 'Güneş Sitesi',
              unitName: 'A Blok D:14',
              isOffline: false,
              showOwnerBadge: true,
              jointlyLiableTotal: Decimal.parse('3122.50'),
              onPayPressed: () {},
              onDetailPressed: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Müşterek sorumluluk'), findsOneWidget);
    expect(find.textContaining('3.122,50'), findsOneWidget);
  });

  testWidgets('HeroBalanceCard hides joint liability badge when zero', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HeroBalanceCard(
              dues: _ownerDues(),
              siteName: 'Güneş Sitesi',
              unitName: 'A Blok D:14',
              isOffline: false,
              showOwnerBadge: true,
              jointlyLiableTotal: Decimal.zero,
              onPayPressed: () {},
              onDetailPressed: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Müşterek sorumluluk'), findsNothing);
  });

  testWidgets(
    'Owner statement keeps paid joint liability month visible with payer and date',
    (tester) async {
      final st = ResidentStatement(
        unitId: 'u-1',
        unitLabel: 'A Blok D:14',
        asOf: DateTime(2026, 11, 20),
        debtors: [
          StatementDebtor(
            debtorType: 'OWNER',
            name: 'Can Öztürk',
            currentDue: Decimal.zero,
            overdue1To30: Decimal.zero,
            overdue31To60: Decimal.zero,
            overdue61To90: Decimal.zero,
            overdue90Plus: Decimal.zero,
            principalOutstanding: Decimal.zero,
            penaltyOutstanding: Decimal.zero,
            totalOutstanding: Decimal.zero,
            advanceBalance: Decimal.zero,
            heldAdvanceBalance: Decimal.zero,
            openItems: const [],
            jointlyLiableTotal: Decimal.zero,
            jointlyLiableOpenItems: const [],
            jointlyLiablePaidItems: [
              StatementJointPaidItem(
                dueId: 'ten-paid-1',
                period: 'Ekim 2026',
                expenseType: 'OPERATIONAL_DUES',
                amountPaid: Decimal.parse('1500.00'),
                paidByRole: 'TENANT',
                paidAt: DateTime(2026, 10, 18),
              ),
            ],
          ),
        ],
        receipts: const [],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentStatementPage(
            unitId: 'u-1',
            subtitle: 'A Blok D:14',
            repository: _FakeStatementRepo(st),
            staffView: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Kiracı borçlarında müşterek sorumluluk'),
        findsOneWidget,
      );
      expect(find.text('Ekim 2026'), findsOneWidget);
      expect(find.text('Kiracı ödedi · 18.10.2026'), findsOneWidget);
      expect(find.textContaining('1.500,00'), findsOneWidget);
    },
  );

  testWidgets(
    'Tenant statement marks shared open item and prints receipt payer role',
    (tester) async {
      final st = ResidentStatement(
        unitId: 'u-1',
        unitLabel: 'A Blok D:14',
        asOf: DateTime(2026, 11, 20),
        debtors: [
          StatementDebtor(
            debtorType: 'TENANT',
            name: 'Ayşe Yılmaz',
            currentDue: Decimal.parse('1500.00'),
            overdue1To30: Decimal.zero,
            overdue31To60: Decimal.zero,
            overdue61To90: Decimal.zero,
            overdue90Plus: Decimal.zero,
            principalOutstanding: Decimal.parse('1500.00'),
            penaltyOutstanding: Decimal.zero,
            totalOutstanding: Decimal.parse('1500.00'),
            advanceBalance: Decimal.zero,
            heldAdvanceBalance: Decimal.zero,
            openItems: [
              StatementOpenItem(
                dueId: 'ten-open-1',
                period: 'Kasım 2026',
                expenseType: 'OPERATIONAL_DUES',
                dueDate: DateTime(2026, 11, 30),
                daysOverdue: 0,
                principalOutstanding: Decimal.parse('1500.00'),
                penaltyOutstanding: Decimal.zero,
                totalOutstanding: Decimal.parse('1500.00'),
                operatingBudgetId: null,
                limitationWarning: false,
                isJointlyLiable: true,
              ),
            ],
            jointlyLiableTotal: Decimal.zero,
            jointlyLiableOpenItems: const [],
          ),
        ],
        receipts: [
          StatementReceipt(
            receiptNumber: 'TAH-2026-000010',
            receiptType: 'COLLECTION',
            issuedAt: DateTime.utc(2026, 10, 12, 9, 30),
            payerRole: 'OWNER',
            paymentChannel: 'CARD',
            totalAmount: Decimal.parse('1500.00'),
            reversed: false,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentStatementPage(
            unitId: 'u-1',
            subtitle: 'A Blok D:14',
            repository: _FakeStatementRepo(st),
            staffView: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // covers: SC-09-03-11
      expect(
        find.textContaining('Kat maliki ile müşterek sorumluluk'),
        findsOneWidget,
      );
      expect(
        find.text(JointLiabilityStrings.tenantExplanation),
        findsOneWidget,
      );
      expect(find.textContaining('Ödeyen: Kat maliki'), findsOneWidget);
    },
  );

  testWidgets(
    'Owner statement renders unknown attribution neutrally without defaulting to tenant',
    (tester) async {
      final st = ResidentStatement(
        unitId: 'u-1',
        unitLabel: 'A Blok D:14',
        asOf: DateTime(2026, 11, 20),
        debtors: [
          StatementDebtor(
            debtorType: 'OWNER',
            name: 'Can Öztürk',
            currentDue: Decimal.zero,
            overdue1To30: Decimal.zero,
            overdue31To60: Decimal.zero,
            overdue61To90: Decimal.zero,
            overdue90Plus: Decimal.zero,
            principalOutstanding: Decimal.zero,
            penaltyOutstanding: Decimal.zero,
            totalOutstanding: Decimal.zero,
            advanceBalance: Decimal.zero,
            heldAdvanceBalance: Decimal.zero,
            openItems: const [],
            jointlyLiableTotal: Decimal.zero,
            jointlyLiableOpenItems: const [],
            jointlyLiablePaidItems: [
              StatementJointPaidItem(
                dueId: 'ten-paid-unknown',
                period: 'Eylül 2026',
                expenseType: 'OPERATIONAL_DUES',
                amountPaid: Decimal.parse('1500.00'),
                paidByRole: 'UNKNOWN',
                paidAt: null,
              ),
            ],
          ),
        ],
        receipts: const [],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentStatementPage(
            unitId: 'u-1',
            subtitle: 'A Blok D:14',
            repository: _FakeStatementRepo(st),
            staffView: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Eylül 2026'), findsOneWidget);
      expect(find.text('Ödendi'), findsOneWidget);
      expect(find.textContaining('Kiracı ödedi'), findsNothing);
      expect(find.textContaining('1.500,00'), findsOneWidget);
    },
  );

  testWidgets(
    'Owner statement renders split payments with both owner and tenant attributions',
    (tester) async {
      final st = ResidentStatement(
        unitId: 'u-1',
        unitLabel: 'A Blok D:14',
        asOf: DateTime(2026, 11, 20),
        debtors: [
          StatementDebtor(
            debtorType: 'OWNER',
            name: 'Can Öztürk',
            currentDue: Decimal.zero,
            overdue1To30: Decimal.zero,
            overdue31To60: Decimal.zero,
            overdue61To90: Decimal.zero,
            overdue90Plus: Decimal.zero,
            principalOutstanding: Decimal.zero,
            penaltyOutstanding: Decimal.zero,
            totalOutstanding: Decimal.zero,
            advanceBalance: Decimal.zero,
            heldAdvanceBalance: Decimal.zero,
            openItems: const [],
            jointlyLiableTotal: Decimal.zero,
            jointlyLiableOpenItems: const [],
            jointlyLiablePaidItems: [
              StatementJointPaidItem(
                dueId: 'ten-paid-split',
                period: 'Ekim 2026',
                expenseType: 'OPERATIONAL_DUES',
                amountPaid: Decimal.parse('600.00'),
                paidByRole: 'OWNER',
                paidAt: DateTime(2026, 10, 17),
              ),
              StatementJointPaidItem(
                dueId: 'ten-paid-split',
                period: 'Ekim 2026',
                expenseType: 'OPERATIONAL_DUES',
                amountPaid: Decimal.parse('900.00'),
                paidByRole: 'TENANT',
                paidAt: DateTime(2026, 10, 18),
              ),
            ],
          ),
        ],
        receipts: const [],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentStatementPage(
            unitId: 'u-1',
            subtitle: 'A Blok D:14',
            repository: _FakeStatementRepo(st),
            staffView: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Siz ödediniz · 17.10.2026'), findsOneWidget);
      expect(find.text('Kiracı ödedi · 18.10.2026'), findsOneWidget);
      expect(find.textContaining('600,00'), findsOneWidget);
      expect(find.textContaining('900,00'), findsOneWidget);
    },
  );
}
