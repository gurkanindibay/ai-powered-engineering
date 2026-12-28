import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/bank_statement_reconciliation_page.dart';
import 'package:sitepulse/ui/components/dues/import_summary_review_dialog.dart';
import 'package:sitepulse/ui/components/manual_unit_assignment_page.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/view_models/reconciliation_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/widgets/reconciliation_confirmation_dialog.dart';
import 'package:sitepulse/ui/features/reconciliation/widgets/reconciliation_debt_view.dart';
import 'package:sitepulse/ui/features/reconciliation/widgets/reconciliation_queue_item_card.dart';
import 'package:sitepulse_data/data/services/bank_file_parser.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'test_fixtures.dart';

FlatPaymentStatus _flat() => FlatPaymentStatus(
  id: '3',
  block: 'A',
  unitNo: 3,
  residentName: 'Oya Çelik',
  isPaid: false,
  amountDue: Decimal.parse('1500.00'),
  daysOverdue: 10,
);

ReconciliationQueueItem _row() => ReconciliationController.buildQueueFromRows(
  [
    (
      rawId: 'TX-1520',
      date: DateTime(2026, 11, 18),
      amount: Decimal.parse('1500.00'),
      description: 'HAVALE - Gönderen: SEVGİ ŞAHİN, daire 3',
      senderName: 'SEVGİ ŞAHİN',
      isIncoming: true,
    ),
  ],
  fallbackPrefix: 'TXN-ROW',
  existingQueue: const [],
  flatsList: [_flat()],
  processedTransactionIds: {},
).single;

void main() {
  // covers: SC-09-10-29
  test('an XLSX sender followed by a unit number reaches the reconciliation API', () {
    String cell(String ref, String value) =>
        '<c r="$ref" t="inlineStr"><is><t>$value</t></is></c>';
    final sheet = '<worksheet><sheetData><row r="17">'
        '${cell('B17', '19.11.2026')}${cell('C17', 'SP2078-FORMER')}'
        '${cell('D17', 'HAVALE - Gönderen: SELİN DEMİR D:2')}'
        '${cell('E17', '1.500,00')}</row></sheetData></worksheet>';
    final bytes = utf8.encode(sheet);
    final archive = Archive()
      ..addFile(ArchiveFile('xl/worksheets/sheet1.xml', bytes.length, bytes));
    final rows = BankFileParser.parseXlsxBytes(ZipEncoder().encodeBytes(archive));
    final queue = ReconciliationController.buildQueueFromRows(
      rows.map((row) => row.match).toList(),
      fallbackPrefix: 'TXN-ROW',
      existingQueue: const [],
      flatsList: [_flat()],
      processedTransactionIds: {},
    );

    expect(rows.single.senderName, 'SELİN DEMİR');
    expect(queue.single.toJson('1')['transaction']['sender_name'], 'SELİN DEMİR');
  });

  // covers: SC-09-04-15
  test('the statement sender travels with the row to the server', () {
    final row = _row();

    expect(row.transaction.senderName, 'SEVGİ ŞAHİN');
    expect(row.toJson('1')['transaction']['sender_name'], 'SEVGİ ŞAHİN');
  });

  // covers: SC-09-04-15
  test('a receipt naming a debtor without a role gives the payer no role', () {
    final receipt = PaymentReceiptDto.fromJson({
      'payer_name': 'SEVGİ ŞAHİN',
      'payer_role': 'TENANT',
      'on_behalf_of_name': 'Oya Çelik',
    });

    expect(receipt.payerRelation, isNull);
    expect(receipt.onBehalfOfType, DebtorType.tenant);
  });

  // covers: SC-09-10-05
  testWidgets('the flat picker shows the late fee split, not a 100% match', (
    tester,
  ) async {
    DateTime? asked;
    await tester.pumpWidget(
      MaterialApp(
        home: ManualUnitAssignmentPage(
          item: _row(),
          flats: [_flat()],
          loadDebtQuote: (valueDate) async {
            asked = valueDate;
            return ReconciliationDebtQuote(
              items: [
                UnitDebtQuote(
                  unitId: '3',
                  debtorType: 'TENANT',
                  principal: Decimal.parse('1500.00'),
                  delayFee: Decimal.parse('20.00'),
                  total: Decimal.parse('1520.00'),
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(asked, DateTime(2026, 11, 18));
    expect(find.textContaining('1.520,00'), findsOneWidget);
    expect(find.textContaining('gecikme tazminatı ₺20,00'), findsOneWidget);
    expect(find.text('%100 Tutar Eşleşmesi'), findsNothing);

    await tester.tap(find.textContaining('A Blok').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('₺20,00 eksik kalır'), findsOneWidget);
  });

  testWidgets('a failed quote is reported, never shown as a match', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ManualUnitAssignmentPage(
          item: _row(),
          flats: [_flat()],
          loadDebtQuote: (_) => Future.error(StateError('offline')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Gecikme tazminatı dahil borç hesaplanamadı.'),
      findsOneWidget,
    );
    expect(find.text('%100 Tutar Eşleşmesi'), findsNothing);
  });

  // covers: SC-09-10-05
  testWidgets('the bulk approval list estimates against the fee-inclusive debt', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportSummaryReviewDialog(
            queue: [_row()],
            fileName: 'ekstre.csv',
            onConfirm: (_, _) async => true,
            onShowUnmatched: () {},
            loadDebtQuote: (_) async => ReconciliationDebtQuote(
              items: [
                UnitDebtQuote(
                  unitId: '3',
                  debtorType: 'TENANT',
                  principal: Decimal.parse('1500.00'),
                  delayFee: Decimal.parse('20.00'),
                  total: Decimal.parse('1520.00'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Borcun tamamı'), findsNothing);
    expect(find.textContaining('Kısmi ödeme'), findsOneWidget);
    expect(find.textContaining('gecikme tazminatı ₺20,00'), findsOneWidget);
    expect(find.textContaining('₺20,00 eksik kalır'), findsOneWidget);
  });

  // covers: SC-09-10-05
  testWidgets('each debtor of a unit is labelled with its role', (tester) async {
    UnitDebtQuote debt(String type) => UnitDebtQuote(
      unitId: '3',
      debtorType: type,
      principal: Decimal.parse('100.00'),
      delayFee: Decimal.zero,
      total: Decimal.parse('100.00'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MatchedDebtPanel(
            quote: Future.value(
              ReconciliationDebtQuote(items: [debt('TENANT'), debt('OWNER')]),
            ),
            unitId: '3',
            paying: Decimal.parse('100.00'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Kiracı · Mevcut Borç'), findsOneWidget);
    expect(find.textContaining('Kat Maliki · Mevcut Borç'), findsOneWidget);
  });

  // covers: SC-09-10-09
  testWidgets('the full-screen row warns about an unpaid late fee', (
    tester,
  ) async {
    final row = _row().copyWith(notes: exactAmountMatchNote);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReconciliationQueueItemCard(
              controller: DashboardController(),
              item: row,
              selectedMatchIds: {},
              update: (fn) => fn(),
              quote: Future.value(
                ReconciliationDebtQuote(
                  items: [
                    UnitDebtQuote(
                      unitId: '3',
                      debtorType: 'TENANT',
                      principal: Decimal.parse('1500.00'),
                      delayFee: Decimal.parse('20.00'),
                      total: Decimal.parse('1520.00'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(exactAmountMatchNote), findsNothing);
    expect(find.textContaining('₺20,00 eksik kalır'), findsOneWidget);
  });

  // covers: SC-11-09-07
  testWidgets('a pending line assigned by hand is not labelled unmatched', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReconciliationQueueItemCard(
              controller: DashboardController(),
              item: _row().copyWith(
                status: 'ESLESTIRILEMEDI',
                assignedUnitId: '3',
              ),
              selectedMatchIds: {},
              update: (fn) => fn(),
              quote: Future.value(ReconciliationDebtQuote(items: [])),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Elle eşleştirildi'), findsOneWidget);
    expect(find.text('Daire Bulunamadı'), findsNothing);
  });

  // covers: SC-09-10-24
  testWidgets(
    'full-screen reconciliation and batch confirmation show sender and owner-advance warning',
    (tester) async {
      final previous = ApiClient.transport;
      addTearDown(() => ApiClient.transport = previous);

      Map<String, dynamic>? confirmBody;
      final queueItemJson = {
        'match_id': 'm5',
        'transaction': {
          'transaction_id': 'TX-5',
          'date': '2026-11-18T00:00:00Z',
          'amount': '1800.00',
          'currency': 'TRY',
          'description': 'CAN ÖZTÜRK D:5',
          'sender_name': 'CAN ÖZTÜRK',
        },
        'matched_unit_id': '5',
        'matched_block': 'A',
        'matched_unit_number': 5,
        'matched_resident_name': 'Deniz Arslan',
        'confidence_score': 95,
        'outstanding_balance': '1520.00',
        'amount_matches_balance': false,
        'status': 'PENDING_APPROVAL',
        'status_code': 'ONAY_BEKLIYOR',
      };

      ApiClient.transport = MockClient((request) async {
        switch (request.url.path) {
          case '/api/v1/bank/statements/reconciliation-queue':
            return http.Response.bytes(
              utf8.encode(json.encode([queueItemJson])),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          case '/api/v1/bank/statements/debt-quote':
            return http.Response.bytes(
              utf8.encode(
                json.encode({
                  'items': [
                    {
                      'unit_id': '5',
                      'debtor_type': 'TENANT',
                      'principal': '1520.00',
                      'delay_fee': '0.00',
                      'total': '1520.00',
                    },
                  ],
                }),
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          case '/api/v1/bank/statements/payer-preview':
            return http.Response.bytes(
              utf8.encode(
                json.encode({
                  'items': [
                    {'match_id': 'm5', 'payer_role': 'OWNER'},
                  ],
                }),
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          case '/api/v1/bank/statements/confirm-reconciliation':
            confirmBody =
                json.decode(request.body) as Map<String, dynamic>;
            return http.Response('{}', 200);
          default:
            return http.Response('null', 200);
        }
      });

      final controller = DashboardController(
        startAuthenticated: true,
        isTestMode: false,
      );
      controller.loadTestFixtures();
      controller.isTestMode = false;
      controller.switchSessionRole(UserRole.siteManager);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BankStatementReconciliationPage(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Full-screen card shows sender instead of tenant, plus occupant & warning.
      expect(find.text(' • CAN ÖZTÜRK'), findsOneWidget);
      expect(find.text(' • Deniz Arslan'), findsNothing);
      expect(find.text('Daire sakini: Deniz Arslan'), findsOneWidget);
      expect(find.text('Tahmini: Avans / peşin ödeme'), findsOneWidget);
      expect(
        find.text(
          'Gönderen kat maliki: kiracı borcu kapanmaz, tutar avansa yazılır.',
        ),
        findsOneWidget,
      );

      // Open batch confirmation dialog ("Eşleştirme ve Tahsilat Onayı").
      final batchBtn = find.textContaining('Seçilenleri Onayla');
      await tester.ensureVisible(batchBtn);
      await tester.pumpAndSettle();
      await tester.tap(batchBtn);
      await tester.pumpAndSettle();

      expect(find.text('Eşleştirme ve Tahsilat Onayı'), findsOneWidget);
      expect(find.text(' • CAN ÖZTÜRK'), findsWidgets);
      expect(find.text(' • Deniz Arslan'), findsNothing);
      expect(find.text('Daire sakini: Deniz Arslan'), findsWidgets);
      expect(find.text('Tahmini: Avans / peşin ödeme'), findsWidgets);
      expect(
        find.text(
          'Gönderen kat maliki: kiracı borcu kapanmaz, tutar avansa yazılır.',
        ),
        findsWidgets,
      );

      // Manager moves payment to tenant debt inside the confirmation dialog.
      final applyBtn = find.byKey(const Key('confirm_apply_other_m5'));
      await tester.ensureVisible(applyBtn);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('Gönderen kat maliki: ödeme kiracı borcuna işlenecek.'),
        findsWidgets,
      );

      final confirmBtn = find.text('Onayla ve Kaydet');
      await tester.ensureVisible(confirmBtn);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(confirmBody?['debtor_assignments'], {'m5': 'TENANT'});
    },
  );

  // covers: SC-09-10-24
  testWidgets(
    'single-item confirmation dialog shows sender and owner-advance warning',
    (tester) async {
      final previous = ApiClient.transport;
      addTearDown(() => ApiClient.transport = previous);

      Map<String, dynamic>? confirmBody;
      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/bank/statements/confirm-reconciliation') {
          confirmBody = json.decode(request.body) as Map<String, dynamic>;
          return http.Response('{}', 200);
        }
        if (request.url.path == '/api/v1/bank/statements/reconciliation-queue') {
          return http.Response('[]', 200);
        }
        return http.Response('{}', 200);
      });

      final controller = DashboardController(
        startAuthenticated: true,
        isTestMode: false,
      );
      controller.loadTestFixtures();
      controller.isTestMode = false;
      controller.switchSessionRole(UserRole.siteManager);

      final item = ReconciliationQueueItem(
        matchId: 'm5-single',
        transaction: BankStatementParsedItem(
          transactionId: 'TX-5-SINGLE',
          date: DateTime(2026, 11, 18),
          amount: Decimal.parse('1800.00'),
          currency: 'TRY',
          description: 'CAN ÖZTÜRK D:5',
          senderName: 'CAN ÖZTÜRK',
        ),
        matchedUnitId: '5',
        matchedBlock: 'A',
        matchedUnitNumber: 5,
        matchedResidentName: 'Deniz Arslan',
        confidenceScore: 95,
        outstandingBalance: Decimal.parse('1520.00'),
        amountMatchesBalance: false,
        status: 'ONAY_BEKLIYOR',
      );
      controller.setReconciliationQueueForTesting([item]);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReconciliationQueueItemCard(
                controller: controller,
                item: item,
                selectedMatchIds: {'m5-single'},
                update: (fn) => fn(),
                quote: Future.value(
                  ReconciliationDebtQuote(
                    items: [
                      UnitDebtQuote(
                        unitId: '5',
                        debtorType: 'TENANT',
                        principal: Decimal.parse('1520.00'),
                        delayFee: Decimal.zero,
                        total: Decimal.parse('1520.00'),
                      ),
                    ],
                  ),
                ),
                payerRoles: Future.value(const {'m5-single': ReconciliationPayer('OWNER')}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Eşleşmeyi Onayla'));
      await tester.pumpAndSettle();

      expect(find.text('Ödeme Eşleştirme Onayı'), findsOneWidget);
      expect(
        find.text('A Blok D:5 (CAN ÖZTÜRK) için ödeme onayı'),
        findsOneWidget,
      );
      expect(find.text(' • Deniz Arslan'), findsNothing);
      expect(find.text('Daire sakini: Deniz Arslan'), findsWidgets);
      expect(
        find.text(
          'Gönderen kat maliki: kiracı borcu kapanmaz, tutar avansa yazılır.',
        ),
        findsWidgets,
      );

      final applyBtn = find.byKey(const Key('confirm_apply_other_m5-single'));
      await tester.ensureVisible(applyBtn);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      final confirmBtn = find.text('Eşleştirmeyi Onayla').last;
      await tester.ensureVisible(confirmBtn);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(confirmBody?['debtor_assignments'], {'m5-single': 'TENANT'});
    },
  );

  // covers: SC-09-10-24
  testWidgets(
    'manual unit assignment confirmation shows owner-advance warning and forwards debtor override',
    (tester) async {
      final flat5 = FlatPaymentStatus(
        id: '5',
        block: 'A',
        unitNo: 5,
        residentName: 'Deniz Arslan',
        hasOwner: true,
        ownerName: 'Can Öztürk',
        isPaid: false,
        amountDue: Decimal.parse('1520.00'),
        daysOverdue: 5,
      );
      final unmatched = ReconciliationQueueItem(
        matchId: 'u5',
        transaction: BankStatementParsedItem(
          transactionId: 'TX-U5',
          date: DateTime(2026, 11, 18),
          amount: Decimal.parse('1800.00'),
          currency: 'TRY',
          description: 'CAN ÖZTÜRK',
          senderName: 'CAN ÖZTÜRK',
        ),
        confidenceScore: 0,
        amountMatchesBalance: false,
        status: 'ESLESTIRILEMEDI',
      );
      ManualAssignmentResult? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.push<ManualAssignmentResult>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ManualUnitAssignmentPage(
                        item: unmatched,
                        flats: [flat5],
                        loadDebtQuote: (_) async => ReconciliationDebtQuote(
                          items: [
                            UnitDebtQuote(
                              unitId: '5',
                              debtorType: 'TENANT',
                              principal: Decimal.parse('1520.00'),
                              delayFee: Decimal.zero,
                              total: Decimal.parse('1520.00'),
                            ),
                          ],
                        ),
                        loadPayerRoles: (_) async => const {'u5': ReconciliationPayer('OWNER')},
                      ),
                    ),
                  );
                },
                child: const Text('Assign'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Assign'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('A Blok D:5'));
      await tester.pumpAndSettle();

      expect(find.text('Ödeme Eşleştirme Onayı'), findsOneWidget);
      expect(find.text('Tahmini: Avans / peşin ödeme'), findsOneWidget);
      expect(
        find.text(
          'Gönderen kat maliki: kiracı borcu kapanmaz, tutar avansa yazılır.',
        ),
        findsOneWidget,
      );

      final applyBtn = find.byKey(const Key('manual_apply_other_u5'));
      await tester.ensureVisible(applyBtn);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      final confirmBtn = find.text('Eşleştirmeyi Onayla');
      await tester.ensureVisible(confirmBtn);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(result?.debtorAssignment, 'TENANT');
    },
  );

  // covers: SC-09-10-24
  testWidgets(
    'confirmation drops stale debtorAssignments when mismatch notice is absent and matches greeting to recipient',
    (tester) async {
      ReconciliationConfirmationResult? result;
      final ownerItem = ReconciliationQueueItem(
        matchId: 'm5-msg',
        transaction: BankStatementParsedItem(
          transactionId: 'TX-5-MSG',
          date: DateTime(2026, 11, 18),
          amount: Decimal.parse('1800.00'),
          currency: 'TRY',
          description: 'CAN ÖZTÜRK D:5',
          senderName: 'CAN ÖZTÜRK',
        ),
        matchedUnitId: '5',
        matchedBlock: 'A',
        matchedUnitNumber: 5,
        matchedResidentName: 'Deniz Arslan',
        confidenceScore: 95,
        outstandingBalance: Decimal.parse('1520.00'),
        amountMatchesBalance: false,
        status: 'ONAY_BEKLIYOR',
      );

      // 1. Stale assignment is dropped when payerRoles no longer shows a mismatch.
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showReconciliationConfirmationPage(
                    context: context,
                    items: [ownerItem],
                    quoteFor: (_) async => ReconciliationDebtQuote(
                      items: [
                        UnitDebtQuote(
                          unitId: '5',
                          debtorType: 'TENANT',
                          principal: Decimal.parse('1520.00'),
                          delayFee: Decimal.zero,
                          total: Decimal.parse('1520.00'),
                        ),
                      ],
                    ),
                    payerRoles: Future.value(const {'m5-msg': ReconciliationPayer('TENANT')}),
                    initialDebtorAssignments: const {'m5-msg': 'TENANT'},
                  );
                },
                child: const Text('Open Stale'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Stale'));
      await tester.pumpAndSettle();

      // Notice is absent, and third-party/tenant debtor greets occupant.
      expect(find.textContaining('tutar avansa yazılır'), findsNothing);
      await tester.tap(
        find.text('Sakine Bilgilendirme Mesajı Gönder (Opsiyonel)'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Sayın Deniz Arslan,'), findsOneWidget);

      await tester.ensureVisible(find.text('Eşleştirmeyi Onayla'));
      await tester.tap(find.text('Eşleştirmeyi Onayla'));
      await tester.pumpAndSettle();
      expect(result?.debtorAssignments, isEmpty);
      expect(result?.optionalMessage, contains('Sayın Deniz Arslan,'));

      // 2. Owner transfer greets owner while going to advance, switches to
      // tenant when moved to tenant debt, and disposes controller cleanly.
      result = null;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showReconciliationConfirmationPage(
                    context: context,
                    items: [ownerItem],
                    quoteFor: (_) async => ReconciliationDebtQuote(
                      items: [
                        UnitDebtQuote(
                          unitId: '5',
                          debtorType: 'TENANT',
                          principal: Decimal.parse('1520.00'),
                          delayFee: Decimal.zero,
                          total: Decimal.parse('1520.00'),
                        ),
                      ],
                    ),
                    payerRoles: Future.value(const {'m5-msg': ReconciliationPayer('OWNER')}),
                  );
                },
                child: const Text('Open Owner'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Owner'));
      await tester.pumpAndSettle();

      final msgCheckbox = find.text(
        'Sakine Bilgilendirme Mesajı Gönder (Opsiyonel)',
      );
      await tester.ensureVisible(msgCheckbox);
      await tester.tap(msgCheckbox);
      await tester.pumpAndSettle();
      expect(find.textContaining('Sayın CAN ÖZTÜRK,'), findsOneWidget);

      final applyBtn = find.byKey(const Key('confirm_apply_other_m5-msg'));
      await tester.ensureVisible(applyBtn);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Sayın Deniz Arslan,'), findsOneWidget);

      await tester.ensureVisible(find.text('Eşleştirmeyi Onayla'));
      await tester.tap(find.text('Eşleştirmeyi Onayla'));
      await tester.pumpAndSettle();
      expect(result?.debtorAssignments, {'m5-msg': 'TENANT'});
      expect(result?.optionalMessage, contains('Sayın Deniz Arslan,'));
    },
  );

  // covers: SC-09-10-27
  testWidgets(
    'a former tenant is warned and can redirect to the current tenant',
    (tester) async {
      String? movedTo;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => MatchedDebtPanel(
                quote: Future.value(
                  ReconciliationDebtQuote(
                    items: [
                      UnitDebtQuote(
                        unitId: '3',
                        debtorType: 'TENANT',
                        principal: Decimal.parse('1500.00'),
                        delayFee: Decimal.zero,
                        total: Decimal.parse('1500.00'),
                      ),
                    ],
                  ),
                ),
                unitId: '3',
                paying: Decimal.parse('1500.00'),
                matchId: 'former',
                payerRoles: Future.value(const {
                  'former': ReconciliationPayer(
                    'TENANT',
                    hasPayableDebt: false,
                  ),
                }),
                movedTo: movedTo,
                estimate: (owed) => Text('estimate: $owed'),
                onMove: (role) => setState(() => movedTo = role),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Gönderenin ödenebilir borcu yok. Diğer borç kapanmaz, tutar avansa yazılır.',
        ),
        findsOneWidget,
      );
      expect(find.text('estimate: 0'), findsOneWidget);
      await tester.tap(find.text('kiracı borcuna işle'));
      await tester.pumpAndSettle();
      expect(movedTo, 'TENANT');
      expect(
        find.text('Gönderen kiracı: ödeme kiracı borcuna işlenecek.'),
        findsOneWidget,
      );
      expect(find.textContaining('estimate: 1500'), findsOneWidget);
    },
  );

  // covers: SC-09-10-28
  testWidgets('same-role estimates use only the sender’s eligible debt', (
    tester,
  ) async {
    final quote = ReconciliationDebtQuote(
      items: [
        UnitDebtQuote(
          unitId: '3',
          debtorType: 'TENANT',
          principal: Decimal.parse('2000.00'),
          delayFee: Decimal.parse('100.00'),
          total: Decimal.parse('2100.00'),
        ),
      ],
    );
    final payer = ReconciliationPayer(
      'TENANT',
      payableDebt: Decimal.parse('525.00'),
      assignmentDebts: {'TENANT': Decimal.parse('525.00')},
    );
    final roles = Future.value({'former': payer});
    expect(
      reconciliationPayableDebt(payer, 'TENANT', quote.items),
      Decimal.parse('525.00'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                MatchedDebtPanel(
                  quote: Future.value(quote),
                  unitId: '3',
                  paying: Decimal.parse('1500.00'),
                  matchId: 'former',
                  payerRoles: roles,
                  estimate: (owed) => Text('panel estimate: $owed'),
                ),
                ImportRowDebt(
                  quote: Future.value(quote),
                  unitId: '3',
                  paying: Decimal.parse('1500.00'),
                  matchId: 'former',
                  payerRoles: roles,
                  onMove: (_) {},
                  estimate: (owed) => Text('import estimate: $owed'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('panel estimate: 525'), findsOneWidget);
    expect(find.textContaining('import estimate: 525'), findsOneWidget);
      expect(find.textContaining('Ödemeye uygun borç:'), findsNWidgets(2));

      final item = ReconciliationQueueItem(
        matchId: 'former',
        transaction: _row().transaction,
        matchedUnitId: '3',
        matchedResidentName: 'Oya Çelik',
        confidenceScore: 100,
        amountMatchesBalance: false,
        status: 'ONAY_BEKLIYOR',
      );
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => showReconciliationConfirmationPage(
              context: context,
              items: [item],
              quoteFor: (_) async => quote,
              payerRoles: roles,
            ),
            child: const Text('Open confirmation'),
          ),
        )),
      ));
      await tester.tap(find.text('Open confirmation'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tahmini: ₺525'), findsOneWidget);
      expect(find.textContaining('Ödemeye uygun borç:'), findsOneWidget);
  });

  // covers: SC-09-10-91
  testWidgets('the batch approval list has no inner scroll box', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showReconciliationConfirmationPage(
              context: context,
              items: [for (var i = 0; i < 4; i++) _row()],
              quoteFor: (_) async => null,
              payerRoles: Future.value(const {}),
              isBatch: true,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final rows = find.byIcon(Icons.apartment);
    expect(rows, findsNWidgets(4));
    expect(
      find.ancestor(of: rows.last, matching: find.byType(Scrollable)),
      findsOneWidget,
    );
  });

}
