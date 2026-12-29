@Tags(['finance', 'core'])
library;

import 'package:decimal/decimal.dart';
import 'package:sitepulse_data/data/services/bank_file_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/reconciliation/view_models/reconciliation_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';

class _RecordingRepo implements ReconciliationRepository {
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

  String? lastSiteId;
  final batchSizes = <int>[];
  List<ReconciliationQueueItem> stagedItems = const [];

  @override
  Future<ReconciliationDebtQuote> debtQuote({
    required String siteId,
    required DateTime valueDate,
  }) async => const ReconciliationDebtQuote(items: []);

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
    batchSizes.add(items.length);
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
  // covers: SC-07-02-16
  test('an IBAN-prefixed pasted description identifies the virtual unit', () {
    final rows = BankFileParser.parseText(
      '19.11.2026;T1-101;TR650020500305777635000003 AYŞE KAYA AİDAT;1.500,00',
    );
    final row = rows.single;
    expect(row.description, 'TR650020500305777635000003 AYŞE KAYA AİDAT');
    expect(row.senderName, 'AYŞE KAYA');
    final flat = FlatPaymentStatus(
      id: 'unit-3',
      block: 'D Blok',
      unitNo: 3,
      residentName: 'Ayşe Kaya',
      amountDue: Decimal.parse('1500'),
      billedAmount: Decimal.parse('1500'),
      collectedAmount: Decimal.zero,
      daysOverdue: 1,
      isPaid: false,
      virtualIban: 'TR650020500305777635000003',
    );
    final match = ReconciliationController.matchTransactionToRoster(
      description: row.description,
      amount: row.amount,
      date: row.date,
      rawId: row.rawId,
      explicitSender: row.senderName,
      flatsList: [flat],
      processedTransactionIds: {},
    );
    expect(match.matchedUnitId, 'unit-3');
    expect(match.isApprovable, isTrue);
  });

  // covers: SC-07-02-17
  test('re-upload replaces stored approvals once per matching transaction', () {
    final approved = _item('approved', 'ONAYLANDI', '1500');
    final duplicate = ReconciliationQueueItem(
      matchId: 'new-import-id',
      transaction: approved.transaction,
      confidenceScore: 100,
      amountMatchesBalance: true,
      status: 'ZATEN_YUKLENDI',
    );
    final different = ReconciliationQueueItem(
      matchId: 'different-import',
      transaction: BankStatementParsedItem(
        transactionId: approved.transaction.transactionId,
        date: DateTime(2026, 11, 20),
        amount: approved.transaction.amount,
        currency: 'TRY',
        description: 'Different transfer',
      ),
      confidenceScore: 0,
      amountMatchesBalance: false,
      status: 'ZATEN_YUKLENDI',
    );
    final merged = ReconciliationController.mergeQueue(
      liveItems: [approved],
      localItems: [duplicate, different],
    );
    expect(merged.map((item) => item.matchId), [
      'new-import-id',
      'different-import',
    ]);
    expect(merged.every((item) => item.isAlreadyUploaded), isTrue);
  });

  test('re-upload consumes each matching approval at most once', () {
    final approved = _item('approved', 'ONAYLANDI', '1500');
    ReconciliationQueueItem duplicate(String id) => ReconciliationQueueItem(
      matchId: id,
      transaction: approved.transaction,
      confidenceScore: 100,
      amountMatchesBalance: true,
      status: 'ZATEN_YUKLENDI',
    );
    final merged = ReconciliationController.mergeQueue(
      liveItems: [approved],
      localItems: [duplicate('first'), duplicate('second')],
    );
    expect(merged.map((item) => item.matchId), ['first', 'second']);
  });

  test('confirmation sends the manager selected flat alongside the automatic match', () {
    final item = _item(
      'p1',
      'ONAY_BEKLIYOR',
      '100.00',
    ).copyWith(matchedUnitId: '14', assignedUnitId: '15');
    final json = item.toJson('site-1');
    expect(json['matched_unit_id'], '14');
    expect(json['assigned_unit_id'], '15');
  });

  test('toJson preserves unmatched and pending statuses instead of forcing pending', () {
    final unmatched = _item('u1', 'ESLESTIRILEMEDI', '250.00').toJson('site-1');
    expect(unmatched['status'], 'UNMATCHED');
    expect(unmatched['status_code'], 'ESLESTIRILEMEDI');

    final pending = _item('p1', 'ONAY_BEKLIYOR', '1500.00').toJson('site-1');
    expect(pending['status'], 'PENDING_APPROVAL');
    expect(pending['status_code'], 'ONAY_BEKLIYOR');
  });

  test(
    'persistQueue stages only unapproved rows (pending and unmatched)',
    () async {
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
    },
  );

  // covers: SC-07-02-97
  test('persistQueue sends a large statement in batches', () async {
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
      for (var i = 0; i < 1200; i++) _item('$i', 'ESLESTIRILEMEDI', '1.00'),
    ]);

    expect(ok, isTrue);
    expect(repo.batchSizes, [500, 500, 200]);
  });

  test(
    'mergeQueue preserves matched and unmatched local rows across refresh',
    () {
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

      expect(merged.map((e) => e.matchId).toList(), [
        'server-1',
        'shared-id',
        'local-matched',
        'local-unmatched',
      ]);
    },
  );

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
    );

    expect(matched.matchedUnitId, 'u-4');
    expect(matched.matchedBlock, 'A Blok');
    expect(matched.matchedUnitNumber, 4);
    expect(matched.status, 'ONAY_BEKLIYOR');
  });

  test('virtual IBAN match takes precedence over a different flat number in description', () {
    final flatA = FlatPaymentStatus(
      id: 'u-1',
      block: 'A Blok',
      unitNo: 1,
      residentName: 'Ayse Demir',
      amountDue: Decimal.parse('1500.00'),
      billedAmount: Decimal.parse('1500.00'),
      collectedAmount: Decimal.zero,
      daysOverdue: 5,
      isPaid: false,
      virtualIban: 'TR62 0020 5000 0986 3791 6000 01',
    );
    final flatB = FlatPaymentStatus(
      id: 'u-7',
      block: 'B Blok',
      unitNo: 7,
      residentName: 'Mehmet Kaya',
      amountDue: Decimal.parse('1500.00'),
      billedAmount: Decimal.parse('1500.00'),
      collectedAmount: Decimal.zero,
      daysOverdue: 5,
      isPaid: false,
    );

    final matched = ReconciliationController.matchTransactionToRoster(
      description: 'B Blok Daire 7 aidat TR620020500009863791600001',
      amount: Decimal.parse('1500.00'),
      date: DateTime(2026, 11, 19),
      rawId: 'TXN-VIBAN-PRECEDENCE',
      flatsList: [flatA, flatB],
      processedTransactionIds: {},
    );

    expect(matched.matchedUnitId, 'u-1');
    expect(matched.matchedBlock, 'A Blok');
    expect(matched.matchedUnitNumber, 1);
  });

  test(
    'virtual IBAN shorter than 16 chars is ignored so regex/name matching runs',
    () {
      final shortIbanFlat = FlatPaymentStatus(
        id: 'u-2',
        block: 'A Blok',
        unitNo: 2,
        residentName: 'Veli Ozturk',
        amountDue: Decimal.parse('1500.00'),
        billedAmount: Decimal.parse('1500.00'),
        collectedAmount: Decimal.zero,
        daysOverdue: 5,
        isPaid: false,
        virtualIban: 'TR12 3456 7890',
      );
      final namedFlat = FlatPaymentStatus(
        id: 'u-9',
        block: 'C Blok',
        unitNo: 9,
        residentName: 'Zeynep Arslan',
        amountDue: Decimal.parse('1500.00'),
        billedAmount: Decimal.parse('1500.00'),
        collectedAmount: Decimal.zero,
        daysOverdue: 5,
        isPaid: false,
      );

      final matched = ReconciliationController.matchTransactionToRoster(
        description: 'TR1234567890 C Blok Daire 9 aidat',
        amount: Decimal.parse('1500.00'),
        date: DateTime(2026, 11, 19),
        rawId: 'TXN-VIBAN-SHORT',
        flatsList: [shortIbanFlat, namedFlat],
        processedTransactionIds: {},
      );

      expect(matched.matchedUnitId, 'u-9');
      expect(matched.matchedBlock, 'C');
      expect(matched.matchedUnitNumber, 9);
    },
  );

  test(
    'virtual IBAN in explicitSender matches when absent from description',
    () {
      final flat = FlatPaymentStatus(
        id: 'u-5',
        block: 'A Blok',
        unitNo: 5,
        residentName: 'Deniz Aydin',
        amountDue: Decimal.parse('1500.00'),
        billedAmount: Decimal.parse('1500.00'),
        collectedAmount: Decimal.zero,
        daysOverdue: 5,
        isPaid: false,
        virtualIban: 'TR62 0020 5000 0986 3791 6000 05',
      );

      final matched = ReconciliationController.matchTransactionToRoster(
        description: 'FAST gelen odeme',
        explicitSender: 'tr62-0020-5000-0986-3791-6000-05',
        amount: Decimal.parse('1500.00'),
        date: DateTime(2026, 11, 19),
        rawId: 'TXN-VIBAN-SENDER',
        flatsList: [flat],
        processedTransactionIds: {},
      );

      expect(matched.matchedUnitId, 'u-5');
      expect(matched.matchedBlock, 'A Blok');
      expect(matched.matchedUnitNumber, 5);
      expect(matched.status, 'ONAY_BEKLIYOR');
    },
  );

  // covers: SC-07-02-10
  test('matchTransactionToRoster resolves compact A-1 references to the matching flat', () {
    final flatA1 = FlatPaymentStatus(
      id: 'u-1',
      block: 'A Blok',
      unitNo: 1,
      residentName: 'Ayşe Kaya',
      amountDue: Decimal.parse('1520.00'),
      billedAmount: Decimal.parse('1520.00'),
      collectedAmount: Decimal.zero,
      daysOverdue: 8,
      isPaid: false,
    );
    final flatB1 = FlatPaymentStatus(
      id: 'u-2',
      block: 'B Blok',
      unitNo: 1,
      residentName: 'Mehmet Yılmaz',
      amountDue: Decimal.parse('1520.00'),
      billedAmount: Decimal.parse('1520.00'),
      collectedAmount: Decimal.zero,
      daysOverdue: 8,
      isPaid: false,
    );

    final matched = ReconciliationController.matchTransactionToRoster(
      description: 'A-1 Ayşe Kaya aidat',
      amount: Decimal.parse('1500.00'),
      date: DateTime(2026, 11, 18),
      rawId: 'REF-AUD5-001',
      flatsList: [flatB1, flatA1],
      processedTransactionIds: {},
    );

    expect(matched.matchedUnitId, 'u-1');
    expect(matched.matchedBlock, 'A');
    expect(matched.matchedUnitNumber, 1);
    expect(matched.status, 'ONAY_BEKLIYOR');
  });

  // covers: SC-07-02-10
  test('matchTransactionToRoster ignores year-like B/2026 tokens as block and flat', () {
    final flatB1 = FlatPaymentStatus(
      id: 'u-2',
      block: 'B Blok',
      unitNo: 1,
      residentName: 'Mehmet Yılmaz',
      amountDue: Decimal.parse('1520.00'),
      billedAmount: Decimal.parse('1520.00'),
      collectedAmount: Decimal.zero,
      daysOverdue: 8,
      isPaid: false,
    );

    final matched = ReconciliationController.matchTransactionToRoster(
      description: 'Ref B/2026 genel odeme',
      amount: Decimal.parse('1500.00'),
      date: DateTime(2026, 11, 18),
      rawId: 'REF-B-2026',
      flatsList: [flatB1],
      processedTransactionIds: {},
    );

    expect(matched.matchedUnitId, isNull);
  });

  // covers: SC-07-02-11
  test(
    'unit-less pending rows are classified as unmatched and not approvable',
    () {
      final unitless = _item('no-unit', 'ONAY_BEKLIYOR', '1500.00');
      expect(unitless.hasUnit, isFalse);
      expect(unitless.isApprovable, isFalse);
      expect(unitless.isUnmatched, isTrue);

      final matched = unitless.copyWith(matchedUnitId: 'u-1');
      expect(matched.hasUnit, isTrue);
      expect(matched.isApprovable, isTrue);
      expect(matched.isUnmatched, isFalse);

      final live = [_item('no-unit', 'ESLESTIRILEMEDI', '1500.00')];
      final merged = ReconciliationController.mergeQueue(
        liveItems: live,
        localItems: [unitless],
      );
      expect(merged.single.isUnmatched, isTrue);
    },
  );
}
