@Tags(['finance', 'ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/reconciliation/widgets/reconciliation_report_section.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  // covers: SC-07-02-18
  testWidgets('report filters wrap and remain selectable within the card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String selected = 'ALL';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 600,
              child: StatefulBuilder(
                builder: (context, setState) {
                  return ReconciliationReportSection(
                    queue: [
                      ReconciliationQueueItem(
                        matchId: 'rejected',
                        transaction: BankStatementParsedItem(
                          transactionId: 'transfer',
                          date: DateTime(2026, 11, 19),
                          amount: Decimal.parse('1500'),
                          currency: 'TRY',
                          description: 'Transfer',
                        ),
                        confidenceScore: 0,
                        amountMatchesBalance: false,
                        status: 'REDDEDILDI',
                      ),
                    ],
                    filterStatus: selected,
                    onFilterChanged: (value) =>
                        setState(() => selected = value),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    final first = find.text('Tümü (1)');
    final rejected = find.text('Reddedilenler (1)');
    expect(first, findsOneWidget);
    expect(rejected, findsOneWidget);
    expect(
      tester.getTopLeft(rejected).dy,
      greaterThan(tester.getTopLeft(first).dy),
    );
    expect(
      tester.getRect(rejected).right,
      lessThanOrEqualTo(
        tester.getRect(find.byType(ReconciliationReportSection)).right,
      ),
    );
    await tester.tap(rejected);
    await tester.pumpAndSettle();
    expect(selected, 'REJECTED');
  });
}
