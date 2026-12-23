@Tags(['finance', 'core'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/view_models/reconciliation_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/views/bank_statement_reconciliation_page.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';

import 'test_fixtures.dart';

class _RejectRepo implements ReconciliationRepository {
  final calls = <String>[];
  bool failReject = false;

  @override
  Future<ReconciliationDebtQuote> debtQuote({
    required String siteId,
    required DateTime valueDate,
  }) async => const ReconciliationDebtQuote(items: []);

  @override
  Future<List<ReconciliationQueueItem>> stageQueue({
    required String siteId,
    required List<ReconciliationQueueItem> items,
  }) async {
    calls.add('stage ${items.single.matchId}');
    return items;
  }

  @override
  Future<ReconciliationQueueItem> rejectMatch({
    required String siteId,
    required String matchId,
    required String reason,
  }) async {
    if (failReject) throw StateError('refused');
    calls.add('reject $siteId $matchId $reason');
    return _unmatched.copyWith(status: 'REDDEDILDI', notes: reason);
  }

  @override
  Future<List<BankCatalogEntry>> banks() async => const [];

  @override
  Future<SiteBankAccount?> bankAccount(String siteId) async => null;

  @override
  Future<SiteBankAccount?> saveBankAccount({
    required String siteId,
    required String bankCode,
    required String iban,
    required String accountHolder,
    required String configuredBy,
  }) async => null;
}

final _unmatched = ReconciliationQueueItem(
  matchId: 'm-1',
  transaction: BankStatementParsedItem(
    transactionId: 'TXN-1',
    date: DateTime(2026, 11, 19),
    amount: Decimal.parse('250.00'),
    currency: 'TRY',
    description: 'Unrelated transfer',
  ),
  confidenceScore: 0,
  amountMatchesBalance: false,
  status: 'ESLESTIRILEMEDI',
);

ReconciliationController _controller(_RejectRepo repo) => ReconciliationController(
  repository: repo,
  isTestModeProvider: () => false,
  siteIdProvider: () => 'site-42',
  activeUnitSiteIdProvider: () => null,
  userIdProvider: () => 'usr-1',
  requestIsCurrent: (_) => true,
);

void main() {
  test('a rejected line is neither pending nor unmatched after a reload', () {
    final item = ReconciliationQueueItem.fromJson(const {
      'match_id': 'm-1',
      'status': 'REJECTED',
      'status_code': 'REDDEDILDI',
    });

    expect(item.isRejected, isTrue);
    expect(item.isPendingApproval, isFalse);
  });

  test('rejectMatch stores the line before rejecting it with the reason', () async {
    final repo = _RejectRepo();

    final rejected = await _controller(repo).rejectMatch(_unmatched, 'Not ours');

    expect(repo.calls, ['stage m-1', 'reject site-42 m-1 Not ours']);
    expect(rejected?.isRejected, isTrue);
  });

  test('rejectMatch reports a refusal by the server', () async {
    final repo = _RejectRepo()..failReject = true;

    expect(await _controller(repo).rejectMatch(_unmatched, 'Not ours'), isNull);
  });

  // covers: SC-09-10-04
  testWidgets('the manager rejects an unmatched line with a reason', (tester) async {
    final controller = DashboardController(startAuthenticated: true)
      ..loadTestFixtures()
      ..switchSessionRole(UserRole.siteManager)
      ..parseBankStatement('HAVALE - UNKNOWN PAYER - ₺250,00');
    final matchId = controller.reconciliationQueue.single.matchId;

    await tester.pumpWidget(
      ListenableBuilder(
        listenable: controller,
        builder: (context, _) => MaterialApp(
          home: Scaffold(body: BankStatementReconciliationPage(controller: controller)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Reddet'));
    await tester.tap(find.text('Reddet'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key(spPromptFieldKey)), 'Not a site transfer');
    await tester.pump();
    await tester.tap(find.byKey(const Key(spPromptSubmitKey)));
    await tester.pumpAndSettle();

    final line = controller.reconciliationQueue.single;
    expect(line.matchId, matchId);
    expect(line.isRejected, isTrue);
    expect(controller.unmatchedBankTransactions, isEmpty);
    expect(find.text('REDDEDİLDİ'), findsOneWidget);
    expect(find.text('Ret gerekçesi: Not a site transfer'), findsOneWidget);
    expect(find.text('Daire Seç & Eşle'), findsNothing);
  });
}
