import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/operating_budget_page.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';

class _Budgets extends Fake implements PaymentsPhase2Repository {
  List<BudgetLine> saved = const [];

  @override
  Future<bool> prorationPolicy({String? siteId}) async => false;

  @override
  Future<BudgetCompliance> compliance({String? siteId}) async =>
      throw StateError('not used');

  @override
  Future<List<OperatingBudget>> budgets({String? siteId}) async => const [];

  @override
  Future<OperatingBudget> previewBudget(
    int fiscalYear,
    List<BudgetLine> lines, {
    String? siteId,
  }) async => OperatingBudget.fromJson({
    'unit_shares': [
      {'unit_id': '1', 'unit_label': 'A-1', 'annual_amount': '360.00'},
      {'unit_id': '2', 'unit_label': 'A-2', 'annual_amount': '840.00'},
    ],
  });

  @override
  Future<OperatingBudget> createBudget(
    int fiscalYear,
    List<BudgetLine> lines, {
    String? siteId,
    String? notes,
  }) async {
    saved = lines;
    throw StateError('stop after recording');
  }
}

class _Units extends Fake implements FinanceOperationsRepository {
  @override
  Future<List<Map<String, dynamic>>> units() async => [
    {'id': '1', 'label': 'A-1'},
    {'id': '2', 'label': 'A-2'},
  ];
}

void main() {
  testWidgets('a meter line is saved with a weight for every unit', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final budgets = _Budgets();
    await tester.pumpWidget(
      MaterialApp(
        home: OperatingBudgetPage(
          siteId: 's1',
          siteName: 'Site',
          repository: budgets,
          units: _Units(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yeni bütçe taslağı'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '1200');
    await tester.tap(find.byKey(const Key('budget_line_key_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Isı pay ölçer').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('budget_line_weight_0_1')),
      '30',
    );
    await tester.enterText(
      find.byKey(const Key('budget_line_weight_0_2')),
      '70',
    );
    await tester.ensureVisible(find.byKey(const Key('budget_preview_button')));
    await tester.tap(find.byKey(const Key('budget_preview_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('budget_preview_2')), findsOneWidget);
    expect(find.byKey(const Key('budget_preview_total')), findsOneWidget);
    await tester.tap(find.textContaining('Taslağı kaydet'));
    await tester.pumpAndSettle();

    expect(budgets.saved.single.toJson()['unit_weights'], [
      {'unit_id': '1', 'weight': 30},
      {'unit_id': '2', 'weight': 70},
    ]);
  });
}
