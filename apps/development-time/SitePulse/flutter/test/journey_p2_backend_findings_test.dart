import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/tr_formats.dart';
import 'package:sitepulse/ui/dashboard/views/past_units_card.dart';
import 'package:sitepulse/ui/features/dues_governance/view_models/accrual_corrections_view_model.dart';
import 'package:sitepulse/ui/features/dues_governance/views/request_accrual_correction_page.dart';
import 'package:sitepulse/ui/payments/resident_self_service.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';
import 'package:sitepulse_domain/domain/repositories/past_unit_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';

class _PastUnits implements PastUnitRepository {
  _PastUnits(this.units);
  final List<PastUnit> units;

  @override
  Future<List<PastUnit>> pastUnits() async => units;
}

class _Statements extends Fake implements PaymentsPhase2Repository {
  @override
  Future<ResidentStatement> statement(String unitId) async =>
      ResidentStatement.fromJson({'unit_id': unitId, 'debtors': <dynamic>[]});
}

class _Corrections extends Fake implements AccrualCorrectionRepository {
  @override
  Future<ResidentStatement> unitStatement(String unitId) async =>
      ResidentStatement.fromJson({
        'unit_id': unitId,
        'unit_label': 'A-1',
        'debtors': [
          {
            'debtor_type': 'OWNER',
            'name': 'Ada Kaya',
            'open_items': [
              {
                'due_id': '7',
                'period': '2026-11',
                'principal_amount': '1500.00',
                'principal_outstanding': '1500.00',
              },
            ],
          },
        ],
      });
}

void main() {
  test('collection rates read with a Turkish decimal comma', () {
    // covers: SC-07-18-24
    expect(trRate(Decimal.parse('17.647')), '%17,6');
    expect(trRate(Decimal.parse('80')), '%80');
    final summary = ComplexCollectionSummary(
      totalExpected: Decimal.parse('1700'),
      totalCollected: Decimal.parse('300'),
    );
    expect(trRate(summary.collectionRate), '%17,6');
  });

  test('the server credit note limit is worded in Turkish', () {
    expect(
      AppStrings.localizeBackendMessage(
        'a credit note must be below the principal of ₺1500.00; cancel instead',
      ),
      startsWith('Alacak dekontu anaparadan (₺1.500,00) düşük olmalıdır'),
    );
  });

  testWidgets('a credit note at or above the principal is refused inline', (
    tester,
  ) async {
    // covers: SC-07-11-30
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final viewModel = AccrualCorrectionsViewModel(repository: _Corrections());
    addTearDown(viewModel.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: RequestAccrualCorrectionPage(
          viewModel: viewModel,
          initialUnitId: '1',
          initialDueId: '7',
          initialKind: AccrualCorrectionKind.creditNote,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('correction_amount_field')),
      '1500',
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Alacak dekontu orijinal anaparadan'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('correction_impact_preview')), findsNothing);
  });

  testWidgets(
    'amount with >2 decimals shows error without preview and switching kind clears it',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final viewModel = AccrualCorrectionsViewModel(repository: _Corrections());
      addTearDown(viewModel.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: RequestAccrualCorrectionPage(
            viewModel: viewModel,
            initialUnitId: '1',
            initialDueId: '7',
            initialKind: AccrualCorrectionKind.creditNote,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('correction_amount_field')),
        '0,001',
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Tutar en fazla 2 kuruş hanesi içerebilir'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('correction_impact_preview')), findsNothing);

      // Switch kind to İptal ve Yeniden Düzenleme: old error, text, and preview stay cleared.
      await tester.tap(find.byKey(const Key('correction_kind_picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('correction_kind_option_REISSUE')));
      await tester.pumpAndSettle();

      expect(
        find.text('Tutar en fazla 2 kuruş hanesi içerebilir'),
        findsNothing,
      );
      expect(find.byKey(const Key('correction_impact_preview')), findsNothing);
      final field = tester.widget<TextFormField>(
        find.descendant(
          of: find.byKey(const Key('correction_amount_field')),
          matching: find.byType(TextFormField),
        ),
      );
      expect(field.controller?.text, isEmpty);
    },
  );

  testWidgets('a moved-out resident is offered their past flat', (tester) async {
    // covers: SC-08-04-09
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PastUnitsCard(
            repository: _PastUnits(const [
              PastUnit(unitId: '14', unitLabel: 'D-14'),
            ]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('past_unit_14')), findsOneWidget);
    expect(find.text('Geçmiş dairelerim'), findsOneWidget);
  });

  testWidgets('a past flat statement offers no self service', (tester) async {
    // covers: SC-08-04-09
    await tester.pumpWidget(
      MaterialApp(
        home: ResidentStatementPage(
          unitId: '14',
          subtitle: 'D-14',
          historyOnly: true,
          repository: _Statements(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(StatementSelfService), findsNothing);
  });
}
