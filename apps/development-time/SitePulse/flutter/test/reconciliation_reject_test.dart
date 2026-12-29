@Tags(['finance', 'core'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/view_models/reconciliation_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/views/bank_statement_reconciliation_page.dart';
import 'package:sitepulse/ui/features/reconciliation/widgets/reconciliation_reject_flow.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_reconciliation_repository.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';

import 'test_fixtures.dart';

class _RejectRepo implements ReconciliationRepository {
  @override
  Future<ReconciliationConfirmOutcome?> confirmMatches({
    required String siteId,
    required List<String> matchIds,
    required List<ReconciliationQueueItem> matches,
    String? optionalMessage,
    required bool rememberSenderIban,
    required bool settlesOwnerCapitalDues,
    Map<String, String> debtorAssignments = const {},
  }) async => throw UnimplementedError();

  @override
  Future<Map<String, ReconciliationPayer>> payerRoles({
    required String siteId,
    required List<ReconciliationQueueItem> items,
    Set<String>? selectedMatchIds,
    Map<String, String> debtorAssignments = const {},
    bool settlesOwnerCapitalDues = false,
  }) async => const {};

  final calls = <String>[];
  bool failReject = false;
  int? refusalStatus;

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
    if (refusalStatus case final status?) {
      throw ApiException(message: 'refused', statusCode: status);
    }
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

Future<void> _submitReason(WidgetTester tester, Finder open) async {
  await tester.tap(open);
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key(spPromptFieldKey)), 'Not a site transfer');
  await tester.pump();
  await tester.tap(find.byKey(const Key(spPromptSubmitKey)));
  await tester.pumpAndSettle();
}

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

  test('rejectMatch passes on a refusal that retrying cannot fix', () async {
    final repo = _RejectRepo()..refusalStatus = 409;

    await expectLater(
      _controller(repo).rejectMatch(_unmatched, 'Not ours'),
      throwsA(isA<ApiException>()),
    );
  });

  test('the repository keeps the status and message of a refused reject', () async {
    final repository = ApiReconciliationRepository(
      client: SitePulseApiClient(
        transport: MockClient(
          (_) async => http.Response('Match m-1 is already rejected', 409),
        ),
      ),
    );

    await expectLater(
      repository.rejectMatch(siteId: 'site-42', matchId: 'm-1', reason: 'Not ours'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 409)
            .having((e) => e.message, 'message', contains('already rejected')),
      ),
    );
  });

  for (final (status, text) in [
    (409, 'Bu hareket daha önce onaylanmış veya reddedilmiş; reddedilemez.'),
    (403, 'Bu hareketi reddetme yetkiniz yok.'),
    (null, 'Banka hareketi reddedilemedi. Lütfen tekrar deneyin.'),
  ]) {
    testWidgets('a reject refused with $status tells the manager why', (tester) async {
      final selected = {'m-1'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => rejectStatementLine(
                  context,
                  _unmatched,
                  (_, _) async {
                    if (status == null) return false;
                    throw ApiException(message: 'refused', statusCode: status);
                  },
                  selectedMatchIds: selected,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await _submitReason(tester, find.text('open'));

      expect(find.text(text), findsOneWidget);
      expect(selected, {'m-1'});
    });
  }

  testWidgets('a rejected line leaves the selection', (tester) async {
    final selected = {'m-1', 'm-2'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => rejectStatementLine(
                context,
                _unmatched,
                (_, _) async => true,
                selectedMatchIds: selected,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await _submitReason(tester, find.text('open'));

    expect(selected, {'m-2'});
  });

  // covers: SC-09-10-04, SC-09-10-99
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
    await _submitReason(tester, find.text('Reddet'));

    final line = controller.reconciliationQueue.single;
    expect(line.matchId, matchId);
    expect(line.isRejected, isTrue);
    expect(controller.unmatchedBankTransactions, isEmpty);
    expect(find.text('REDDEDİLDİ'), findsOneWidget);
    expect(find.text('Ret gerekçesi: Not a site transfer'), findsOneWidget);
    expect(find.text('Daire Seç & Eşle'), findsNothing);

    // #2145: the rejected line has a chip of its own, so the chips add up.
    expect(find.text('Tümü (1)'), findsOneWidget);
    expect(find.text('Eşleşmeyenler (0)'), findsOneWidget);
    await tester.ensureVisible(find.text('Reddedilenler (1)'));
    await tester.tap(find.text('Reddedilenler (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Reddedilen İşlemler'), findsOneWidget);
    expect(find.text('REDDEDİLDİ'), findsOneWidget);
  });
}
