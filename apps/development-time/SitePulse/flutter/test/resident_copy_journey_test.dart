import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/resident_self_service.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

ResidentStatement _statement(List<Map<String, Object?>> openItems) =>
    ResidentStatement.fromJson({
      'unit_id': '5',
      'unit_label': 'A Blok D:5',
      'debtors': [
        {
          'debtor_type': 'OWNER',
          'name': 'Ahmet',
          'total_outstanding': '0',
          'open_items': openItems,
        },
      ],
      'receipts': <Object?>[],
    });

class _Statements implements PaymentsPhase2Repository {
  @override
  Future<ResidentStatement> statement(String unitId) async =>
      _statement(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Actions implements PaymentsPhase3Repository {
  @override
  Future<List<VirmanRequestItem>> unitVirmanRequests(String unitId) async => [];

  @override
  Future<List<DisputeItem>> unitDisputes(String unitId) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('staff read a settled account without second-person copy', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ResidentStatementPage(
          unitId: '5',
          subtitle: 'A Blok D:5',
          repository: _Statements(),
          staffView: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Borç yok'), findsOneWidget);
    expect(find.text('Borcunuz yok'), findsNothing);
  });

  testWidgets('dispute sits below the pay checkbox of a debt', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatementSelfService(
              unitId: '5',
              statement: _statement([
                {
                  'due_id': '9',
                  'period': 'Ekim 2026',
                  'total_outstanding': '150.00',
                },
              ]),
              onChanged: () {},
              repository: _Actions(),
            ),
          ),
        ),
      ),
    );

    final tile = tester.widget<CheckboxListTile>(
      find.byKey(const Key('designate_9')),
    );
    expect(tile.controlAffinity, ListTileControlAffinity.leading);
    expect(tile.secondary, isNull);
    expect(
      tester.getTopLeft(find.byKey(const Key('dispute_9'))).dy,
      greaterThanOrEqualTo(
        tester.getBottomLeft(find.byKey(const Key('designate_9'))).dy,
      ),
    );
  });
}
