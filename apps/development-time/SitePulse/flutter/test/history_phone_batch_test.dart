@Tags(['finance'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/payments/receipt_actions.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';

class _Repo implements PaymentsPhase2Repository {
  final exported = <String>[];

  @override
  Future<ResidentStatement> statement(String unitId) async =>
      ResidentStatement.fromJson({
        'unit_id': unitId,
        'unit_label': 'A-1',
        'as_of': '2026-10-10',
        'debtors': <dynamic>[],
        'receipts': [
          {
            'receipt_number': 'TAH-2026-000002',
            'receipt_type': 'COLLECTION',
            'issued_at': '2026-10-10T07:00:00Z',
            'payer_role': 'OWNER',
            'payment_channel': 'CASH',
            'total_amount': '1500.00',
            'periods': ['2026-10'],
          },
        ],
      });

  @override
  Future<List<int>> statementPdf(String unitId) async {
    exported.add(unitId);
    return [1, 2, 3];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // covers: SC-11-05-97
  testWidgets('the statement exports and names the month of each receipt', (
    tester,
  ) async {
    final repo = _Repo();
    await tester.pumpWidget(
      MaterialApp(
        home: ResidentStatementPage(
          unitId: 'u-1',
          subtitle: 'A-1',
          repository: repo,
          staffView: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final row = find.textContaining('Ekim 2026 · ');
    expect(row, findsOneWidget);
    expect(find.textContaining('TAH-2026-000002 · 10.10.2026'), findsOneWidget);
    expect(find.textContaining(RegExp(r'10\.10\.2026 \d\d:')), findsNothing);

    await tester.ensureVisible(find.text('Ekstreyi indir (PDF)'));
    await tester.tap(find.text('Ekstreyi indir (PDF)'));
    await tester.pumpAndSettle();
    expect(repo.exported, ['u-1']);

    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Ödenen ay'), findsOneWidget);
    expect(find.text('Makbuz PDF indir'), findsOneWidget);
  });

  // covers: SC-11-05-97
  test('the statement file is named after its date', () {
    expect(
      statementPdfFileName(DateTime(2026, 10, 3)),
      'hesap-ekstresi-2026-10-03.pdf',
    );
    expect(statementPdfFileName(null), 'hesap-ekstresi.pdf');
  });

  // covers: SC-07-27-07
  testWidgets('three bottom actions stack on a phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            bottomNavigationBar: AppFullscreenPage.buildBottomBar(
              context: context,
              children: [
                for (final label in ['Kopyala', 'WhatsApp ile Paylaş', 'Kapat'])
                  OutlinedButton(onPressed: () {}, child: Text(label)),
              ],
            ),
          ),
        ),
      ),
    );

    final first = tester.getRect(find.byType(OutlinedButton).at(0));
    final second = tester.getRect(find.byType(OutlinedButton).at(1));
    expect(second.top, greaterThan(first.bottom));
    expect(second.width, first.width);
  });
}
