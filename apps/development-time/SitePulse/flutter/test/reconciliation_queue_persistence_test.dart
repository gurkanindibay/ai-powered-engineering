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
  Future<ReconciliationQueueItem> rejectMatch({
    required String siteId,
    required String matchId,
    required String reason,
  }) async => throw UnimplementedError();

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
}
