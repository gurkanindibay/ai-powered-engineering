import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/resident_year_statements.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/resident_year_statement.dart';
import 'package:sitepulse_domain/domain/repositories/resident_year_statement_repository.dart';

class _Years implements ResidentYearStatementRepository {
  final List<ResidentYearStatement> rows;
  _Years(this.rows);

  @override
  Future<List<ResidentYearStatement>> yearStatements(String unitId) async =>
      rows;

  @override
  Future<List<int>> yearStatementPdf(String unitId, int fiscalYear) async =>
      const [];
}

Future<void> _pump(
  WidgetTester tester,
  List<ResidentYearStatement> rows, {
  List<StatementDebtor> currentDebtors = const [],
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ResidentYearStatements(
          unitId: '1',
          repository: _Years(rows),
          currentDebtors: currentDebtors,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // covers: SC-07-20-14
  testWidgets('shows a closed year with its figures and PDF', (tester) async {
    await _pump(tester, [
      ResidentYearStatement.fromJson(const {
        'fiscal_year': 2027,
        'is_final': true,
        'debtor_type': 'OWNER',
        'opening_balance': '150.00',
        'charges': '1200.00',
        'late_fees': '12.50',
        'paid': '900.00',
        'closing_balance': '462.50',
      }),
    ]);

    expect(find.text('Yıllık ekstre'), findsOneWidget);
    // covers: SC-07-20-27
    expect(find.text('Açılış bakiyesi'), findsOneWidget);
    expect(find.textContaining('Devreden bakiye'), findsNothing);
    expect(find.textContaining('Aşağıdaki güncel borç'), findsOneWidget);
    expect(find.text('2027 · Kat maliki · Kesinleşti'), findsOneWidget);
    expect(find.textContaining('462,50'), findsOneWidget);
    expect(find.text('Avans bakiyesi'), findsNothing);
    expect(find.text('2027 ekstresini indir (PDF)'), findsOneWidget);
  });

  testWidgets('shows year-end advance balance when held at year end', (
    tester,
  ) async {
    await _pump(tester, [
      ResidentYearStatement.fromJson(const {
        'fiscal_year': 2026,
        'is_final': true,
        'debtor_type': 'OWNER',
        'opening_balance': '0.00',
        'charges': '2521.84',
        'late_fees': '0.00',
        'paid': '2521.84',
        'closing_balance': '0.00',
        'advance_balance': '1335.95',
      }),
    ]);

    expect(find.text('Avans bakiyesi'), findsOneWidget);
    expect(find.textContaining('1.335,95'), findsOneWidget);
  });

  // covers: SC-07-20-18
  testWidgets('shows the correction line the staff statement shows', (
    tester,
  ) async {
    await _pump(tester, [
      ResidentYearStatement.fromJson(const {
        'fiscal_year': 2026,
        'is_final': true,
        'debtor_type': 'OWNER',
        'opening_balance': '0.00',
        'charges': '2501.00',
        'late_fees': '37.30',
        'adjustments': '-10.08',
        'paid': '1250.50',
        'closing_balance': '1277.72',
      }),
    ]);

    expect(find.text('Düzeltme'), findsOneWidget);
    expect(find.textContaining('10,08'), findsOneWidget);
    expect(find.textContaining('2.501,00'), findsOneWidget);
  });

  testWidgets('a draft year says it can still change', (tester) async {
    await _pump(tester, [
      ResidentYearStatement.fromJson(const {
        'fiscal_year': 2027,
        'is_final': false,
        'debtor_type': 'OWNER',
        'opening_balance': '0',
        'charges': '0',
        'late_fees': '0',
        'paid': '0',
        'closing_balance': '0',
      }),
    ]);

    expect(find.text('Genel kurul onayına kadar değişebilir.'), findsOneWidget);
  });

  testWidgets('takes no space before a year is closed', (tester) async {
    await _pump(tester, const []);

    expect(find.text('Yıllık ekstre'), findsNothing);
  });

  // covers: SC-07-20-25
  testWidgets('bridges the year-end closing balance to the live total', (
    tester,
  ) async {
    await _pump(
      tester,
      [
        ResidentYearStatement.fromJson(const {
          'fiscal_year': 2026,
          'is_final': true,
          'debtor_type': 'TENANT',
          'opening_balance': '0.00',
          'charges': '6000.00',
          'late_fees': '612.50',
          'paid': '0.00',
          'closing_balance': '6612.50',
        }),
      ],
      currentDebtors: [
        StatementDebtor.fromJson(const {
          'debtor_type': 'TENANT',
          'name': 'Ayşe Kiracı',
          'total_outstanding': '8225.00',
          'penalty_outstanding': '725.00',
          'open_items': [
            {
              'due_id': 'jan-2027',
              'period': 'Ocak 2027',
              'principal_outstanding': '1500.00',
              'penalty_outstanding': '0.00',
              'total_outstanding': '1500.00',
              'days_overdue': 0,
            },
          ],
        }),
      ],
    );

    expect(
      find.text(
        'Kapanıştan sonra tahsil edilen: Ocak 2027 aidatı ₺1.500,00 + gecikme ₺112,50 '
        '= güncel borç ₺8.225,00',
      ),
      findsOneWidget,
    );
  });

  test('labels a difference not explained by late fees neutrally', () {
    final statement = ResidentYearStatement.fromJson(const {
      'fiscal_year': 2026,
      'is_final': true,
      'debtor_type': 'TENANT',
      'opening_balance': '0.00',
      'charges': '6000.00',
      'late_fees': '612.50',
      'paid': '0.00',
      'closing_balance': '6612.50',
    });
    final corrected = StatementDebtor.fromJson(const {
      'debtor_type': 'TENANT',
      'name': 'Ayşe Kiracı',
      'total_outstanding': '8212.50',
      'penalty_outstanding': '612.50',
      'open_items': [
        {
          'due_id': 'jan-2027',
          'period': 'Ocak 2027',
          'principal_outstanding': '1500.00',
          'penalty_outstanding': '0.00',
          'total_outstanding': '1500.00',
          'days_overdue': 0,
        },
      ],
    });
    expect(
      yearStatementBridgeLine(statement, corrected),
      'Kapanıştan sonra tahsil edilen: Ocak 2027 aidatı ₺1.500,00 + fark ₺100,00 '
      '= güncel borç ₺8.212,50',
    );
  });
}
