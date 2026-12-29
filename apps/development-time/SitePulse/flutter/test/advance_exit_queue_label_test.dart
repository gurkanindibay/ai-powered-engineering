@Tags(['finance', 'ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/advance_exit_settlement_queue.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _Queue extends Fake implements PaymentsPhase3Repository {
  @override
  Future<List<AdvanceExitSettlement>> advanceExitSettlements() async => [
    AdvanceExitSettlement.fromJson({
      'id': 1,
      'site_id': 's1',
      'unit_id': '6',
      'unit_label': 'A Blok D:6',
      'kind': 'PAYOUT',
      'source_debtor': 'OWNER',
      'amount': Decimal.fromInt(1250).toString(),
      'beneficiary_name': 'Ayşe Yılmaz',
      'requested_by': 'Yönetici',
      'status': 'PENDING',
    }),
  ];
}

class _EmptyQueue extends Fake implements PaymentsPhase3Repository {
  @override
  Future<List<AdvanceExitSettlement>> advanceExitSettlements() async =>
      const [];
}

void main() {
  // covers: SC-09-07-02
  testWidgets('the exit advance queue names the flat by block and door', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: AdvanceExitSettlementQueuePage(repository: _Queue())),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('A Blok D:6 ·'), findsOneWidget);
    expect(find.textContaining('Daire 6'), findsNothing);
  });

  testWidgets('the empty exit advance queue uses Turkish copy without payout', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AdvanceExitSettlementQueuePage(repository: _EmptyQueue()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Yeni ödeme iadesi ve borçlu aktarım talepleri burada görünür.'),
      findsOneWidget,
    );
    expect(find.textContaining(RegExp('payout', caseSensitive: false)), findsNothing);
  });
}
