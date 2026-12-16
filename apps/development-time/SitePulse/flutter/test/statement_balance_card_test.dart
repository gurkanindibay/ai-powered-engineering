import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/year_close/statement_balance_card.dart';
import 'package:sitepulse_domain/domain/repositories/statement_balance_repository.dart';

class _Statements implements StatementBalanceRepository {
  _Statements({this.ledgerBalance});

  final Decimal? ledgerBalance;
  final recorded = <(String, String, Decimal)>[];

  @override
  Future<YearEndStatementBalances> yearEndStatements(int year) async =>
      YearEndStatementBalances(
        businessDate: '2026-12-31',
        ledgerBalance: ledgerBalance,
        accounts: const [
          StatementBalanceAccount(id: '7', bankName: 'Bank One', iban: 'TR00'),
        ],
      );

  @override
  Future<void> recordStatementBalance({
    required String accountId,
    required String businessDate,
    required Decimal closingBalance,
  }) async => recorded.add((accountId, businessDate, closingBalance));
}

void main() {
  // covers: SC-07-17-13
  testWidgets('records the typed statement balance for the account', (
    tester,
  ) async {
    final repository = _Statements();
    var saved = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatementBalanceCard(
            year: 2026,
            repository: repository,
            onSaved: () => saved++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('statement_balance_7')),
      '1.250,75',
    );
    await tester.tap(find.byKey(const Key('statement_balance_save_7')));
    await tester.pumpAndSettle();

    expect(repository.recorded, [
      ('7', '2026-12-31', Decimal.parse('1250.75')),
    ]);
    expect(saved, 1);
  });

  testWidgets('shows ledger bank balance as reference without prefilling input', (
    tester,
  ) async {
    final repository = _Statements(ledgerBalance: Decimal.parse('8499.99'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatementBalanceCard(
            year: 2026,
            repository: repository,
            onSaved: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('statement_ledger_balance')), findsOneWidget);
    expect(find.textContaining('8.499,99'), findsOneWidget);
    final field = tester.widget<TextFormField>(
      find.descendant(
        of: find.byKey(const Key('statement_balance_7')),
        matching: find.byType(TextFormField),
      ),
    );
    expect(field.controller?.text, isEmpty);
    expect(find.byKey(const Key('statement_balance_difference')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('statement_balance_7')),
      '8.400,00',
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('statement_balance_difference')),
      findsOneWidget,
    );
    expect(find.textContaining('Fark: -₺99,99'), findsOneWidget);
  });
}
