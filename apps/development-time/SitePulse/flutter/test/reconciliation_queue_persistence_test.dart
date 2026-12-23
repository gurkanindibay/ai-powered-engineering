@Tags(['finance', 'core'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/reconciliation/view_models/reconciliation_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';

class _RecordingRepo implements ReconciliationRepository {
  String? lastSiteId;
  List<ReconciliationQueueItem> stagedItems = const [];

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

  @override
  Future<List<ReconciliationQueueItem>> stageQueue({
    required String siteId,
    required List<ReconciliationQueueItem> items,
  }) async {
    lastSiteId = siteId;
    stagedItems = List.of(items);
    return items;
  }
}

ReconciliationQueueItem _item(String id, String status, String amount) =>
    ReconciliationQueueItem(
      matchId: id,
      transaction: BankStatementParsedItem(
        transactionId: 'TXN-$id',
        date: DateTime(2026, 11, 19),
        amount: Decimal.parse(amount),
        currency: 'TRY',
        description: 'Transfer $id',
      ),
      confidenceScore: status == 'ONAY_BEKLIYOR' ? 95 : 0,
      amountMatchesBalance: status == 'ONAY_BEKLIYOR',
      status: status,
    );

void main() {
  test('toJson preserves unmatched and pending statuses instead of forcing pending', () {
    final unmatched = _item('u1', 'ESLESTIRILEMEDI', '250.00').toJson('site-1');
    expect(unmatched['status'], 'UNMATCHED');
    expect(unmatched['status_code'], 'ESLESTIRILEMEDI');

    final pending = _item('p1', 'ONAY_BEKLIYOR', '1500.00').toJson('site-1');
    expect(pending['status'], 'PENDING_APPROVAL');
    expect(pending['status_code'], 'ONAY_BEKLIYOR');
  });

  test('persistQueue stages only unapproved rows (pending and unmatched)', () async {
    final repo = _RecordingRepo();
    final controller = ReconciliationController(
      repository: repo,
      isTestModeProvider: () => false,
      siteIdProvider: () => 'site-42',
      activeUnitSiteIdProvider: () => null,
      userIdProvider: () => 'usr-1',
      requestIsCurrent: (_) => true,
    );

    final ok = await controller.persistQueue([
      _item('1', 'ONAY_BEKLIYOR', '1500.00'),
      _item('2', 'ESLESTIRILEMEDI', '250.00'),
      _item('3', 'ONAYLANDI', '1200.00'),
      _item('4', 'MUKERRER_ISLEM', '900.00'),
    ]);

    expect(ok, isTrue);
    expect(repo.lastSiteId, 'site-42');
    expect(repo.stagedItems.map((e) => e.matchId).toList(), ['1', '2']);
  });

  test('mergeQueue preserves matched and unmatched local rows across refresh', () {
    final live = [
      _item('server-1', 'ONAYLANDI', '1000.00'),
      _item('shared-id', 'ONAY_BEKLIYOR', '1500.00'),
    ];
    final local = [
      _item('shared-id', 'ONAY_BEKLIYOR', '1500.00'),
      _item('local-matched', 'ONAY_BEKLIYOR', '1200.00'),
      _item('local-unmatched', 'ESLESTIRILEMEDI', '250.00'),
      _item('local-approved', 'ONAYLANDI', '900.00'),
    ];

    final merged = ReconciliationController.mergeQueue(
      liveItems: live,
      localItems: local,
    );

    expect(
      merged.map((e) => e.matchId).toList(),
      ['server-1', 'shared-id', 'local-matched', 'local-unmatched'],
    );
  });

  test('mergeQueue keeps local rows whose generated transactionId matches a live row', () {
    final live = [
      ReconciliationQueueItem(
        matchId: 'nov-1',
        transaction: BankStatementParsedItem(
          transactionId: 'FILE-ROW-1',
          date: DateTime(2026, 11, 10),
          amount: Decimal.parse('1500.00'),
          currency: 'TRY',
          description: 'Nov transfer',
        ),
        confidenceScore: 95,
        amountMatchesBalance: true,
        status: 'ONAYLANDI',
      ),
    ];
    final local = [
      ReconciliationQueueItem(
        matchId: 'dec-1',
        transaction: BankStatementParsedItem(
          transactionId: 'FILE-ROW-1',
          date: DateTime(2026, 12, 10),
          amount: Decimal.parse('1800.00'),
          currency: 'TRY',
          description: 'Dec transfer',
        ),
        confidenceScore: 95,
        amountMatchesBalance: true,
        status: 'ONAY_BEKLIYOR',
      ),
    ];

    final merged = ReconciliationController.mergeQueue(
      liveItems: live,
      localItems: local,
    );

    expect(merged.map((e) => e.matchId).toList(), ['nov-1', 'dec-1']);
  });

  // covers: SC-07-02-08
  test('matchTransactionToRoster matches a flat by virtual IBAN with no name or flat number', () {
    final flat = FlatPaymentStatus(
      id: 'u-4',
      block: 'A Blok',
      unitNo: 4,
      residentName: 'Canan Yilmaz',
      amountDue: Decimal.parse('1500.00'),
      billedAmount: Decimal.parse('1500.00'),
      collectedAmount: Decimal.zero,
      daysOverdue: 5,
      isPaid: false,
      virtualIban: 'TR62 0020 5000 0986 3791 6000 04',
    );

    final matched = ReconciliationController.matchTransactionToRoster(
      description: 'FAST gelen tr620020500009863791600004 odeme',
      amount: Decimal.parse('1500.00'),
      date: DateTime(2026, 11, 19),
      rawId: 'TXN-VIBAN-1',
      flatsList: [flat],
      processedTransactionIds: {},
      processedUnitKeys: {},
    );

    expect(matched.matchedUnitId, 'u-4');
    expect(matched.matchedBlock, 'A Blok');
    expect(matched.matchedUnitNumber, 4);
    expect(matched.status, 'ONAY_BEKLIYOR');
  });
}
