import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/waiting_approvals_card.dart';
import 'package:sitepulse/ui/payments/finance/dispute_cards.dart';
import 'package:sitepulse/ui/payments/resident_dispute_list.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _Years extends Fake implements FiscalYearRepository {
  @override
  Future<List<FiscalYearOverview>> fiscalYearTimeline() async => const [
    FiscalYearOverview(
      year: 2026,
      state: 'AUDITED',
      closedMonthCount: 12,
      months: [],
    ),
  ];
}

class _Repository extends Fake implements PaymentsPhase3Repository {
  _Repository({this.waiting = const [], this.hasAccountant = false});

  final List<WaitingApproval> waiting;
  final bool hasAccountant;

  @override
  Future<List<WaitingApproval>> waitingApprovals() async => waiting;

  @override
  Future<SiteModeStatus> siteMode() async =>
      SiteModeStatus.fromJson({'has_accountant': hasAccountant});
}

DisputeItem _dispute(String status, {String open = '1675.00'}) => DisputeItem(
  id: 1,
  unitId: '31',
  dueId: '134',
  reason: 'Nakit ödedim',
  status: status,
  unitLabel: 'A Blok D:2',
  debtorName: 'Ali Veli',
  period: 'Eylül 2026',
  expenseType: 'OPERATIONAL_DUES',
  openAmount: Decimal.parse(open),
  resolutionNote: status == 'OPEN' ? null : 'Dekont bulundu',
);

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _cards(DisputeItem d, {bool hasAccountant = false}) => DisputeCards(
  disputes: [d],
  repository: _Repository(hasAccountant: hasAccountant),
  loadDues: (_) => throw UnimplementedError(),
  onDecide: (_, _, _) async {},
  onRequested: () {},
);

void main() {
  // covers: SC-11-05-22
  testWidgets('a dispute card names the flat, person, month and amount', (
    tester,
  ) async {
    await _pump(tester, _cards(_dispute('OPEN')));

    expect(find.text('A Blok D:2 · Ali Veli'), findsOneWidget);
    expect(find.textContaining('Eylül 2026'), findsOneWidget);
    expect(find.textContaining('1.675,00'), findsOneWidget);
    expect(find.textContaining('#134'), findsNothing);
    expect(find.byKey(const Key('dispute_accept_1')), findsOneWidget);
    expect(find.byKey(const Key('dispute_correct_1')), findsNothing);
  });

  // covers: SC-11-05-22
  testWidgets('an accepted dispute offers the correction and the waiver', (
    tester,
  ) async {
    await _pump(tester, _cards(_dispute('ACCEPTED')));

    expect(find.byKey(const Key('dispute_correct_1')), findsOneWidget);
    expect(find.byKey(const Key('dispute_waive_1')), findsOneWidget);
  });

  // covers: SC-11-05-22
  testWidgets('with an accountant the waiver is named, not offered', (
    tester,
  ) async {
    await _pump(tester, _cards(_dispute('ACCEPTED'), hasAccountant: true));

    expect(find.byKey(const Key('dispute_waive_1')), findsNothing);
    expect(find.textContaining('muhasebecisi açar'), findsOneWidget);
  });

  // covers: SC-11-05-22
  testWidgets('a settled debt offers nothing further', (tester) async {
    await _pump(tester, _cards(_dispute('ACCEPTED', open: '0')));

    expect(find.byKey(const Key('dispute_correct_1')), findsNothing);
  });

  // covers: SC-11-05-23
  testWidgets('the resident reads the outcome and the answer', (tester) async {
    await _pump(
      tester,
      ResidentDisputeList(load: () async => [_dispute('REJECTED')]),
    );

    expect(find.text('İtirazlarım'), findsOneWidget);
    expect(find.textContaining('Dekont bulundu'), findsOneWidget);
    expect(find.text('Reddedildi'), findsOneWidget);
  });

  // covers: SC-11-05-24
  testWidgets('the home card counts each waiting queue', (tester) async {
    await _pump(
      tester,
      WaitingApprovalsCard(
        siteName: 'Begonya',
        repository: _Repository(
          waiting: const [
            WaitingApproval(queue: 'ADJUSTMENTS', count: 2),
            WaitingApproval(queue: 'SELLER_PAYS_OVERRIDES', count: 1),
            WaitingApproval(queue: 'PAYMENT_REASSIGNMENTS', count: 3),
          ],
        ),
      ),
    );

    expect(find.text('Onayınızı bekleyenler'), findsOneWidget);
    expect(find.text('Vazgeçme ve silme talepleri'), findsOneWidget);
    expect(find.text('Satıcı öder talepleri'), findsOneWidget);
    expect(find.text('Ödeme aktarım talepleri'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  // covers: SC-11-05-24
  testWidgets(
    'the home card counts an assembly decision waiting for the manager',
    (tester) async {
      await _pump(
        tester,
        WaitingApprovalsCard(
          siteName: 'Begonya',
          repository: _Repository(),
          fiscalYears: _Years(),
          includeAssemblyDecision: true,
        ),
      );

      expect(find.text('Genel kurul kararı'), findsOneWidget);
      expect(
        find.byKey(const Key('waiting_approval_assembly')),
        findsOneWidget,
      );
    },
  );

  // covers: SC-11-05-24
  testWidgets('the home card is hidden when nothing waits', (tester) async {
    await _pump(
      tester,
      WaitingApprovalsCard(siteName: 'Begonya', repository: _Repository()),
    );

    expect(find.text('Onayınızı bekleyenler'), findsNothing);
  });
}
