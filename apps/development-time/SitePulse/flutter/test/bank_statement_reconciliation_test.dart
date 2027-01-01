@Tags(['finance'])
library;
import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:sitepulse_data/data/repositories/api_reconciliation_repository.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_data/data/services/bank_file_parser.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/bank_statement_reconciliation_page.dart';
import 'package:sitepulse/ui/components/manual_unit_assignment_page.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/widgets/reconciliation_account_section.dart';
import 'test_fixtures.dart';

void main() {
  group('Bank Statement Parser & Automated Reconciliation Tests (STORY-07-02)', () {
    late DashboardController controller;

    setUp(() {
      controller = DashboardController(startAuthenticated: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
    });

    tearDownAll(() async {
      try {
        final url = Uri.parse('http://localhost:8080/api/v1/system/reset-demo-data');
        await http.post(url).timeout(const Duration(seconds: 2));
      } catch (_) {}
    });

    test('when parsing turkish bank excel line then identifies unit A Blok D:14 with 100 percent confidence and exact amount', () {
      const line = 'HAVALE - AHMET YILMAZ A BLOK D:14 EYLUL AIDAT - ₺1.423,33';

      controller.parseBankStatement(line);

      expect(controller.reconciliationQueue.length, 1);
      final match = controller.reconciliationQueue.first;

      expect(match.matchedUnitDesc, 'A Blok D:14');
      expect(match.matchedBlock, 'A');
      expect(match.matchedUnitNumber, 14);
      expect(match.matchedResidentName, 'Ahmet Yılmaz');
      expect(match.confidenceScore, 100);
      expect(match.transaction.amount, Decimal.parse('1423.33'));
      expect(match.amountMatchesBalance, true);
      expect(match.status, 'ONAY_BEKLIYOR');
    });

    test('when parsing swift mt940 statement with MT940 bank configured then extracts transaction and matches flat', () {
      controller.configureBankAccount(
        bankCode: 'VAKIFBANK',
        iban: 'TR120001500000000000001001',
        accountHolder: 'Begonya Sitesi Yönetimi',
      );

      const mt940 = ':20:STARTMR\n'
          ':25:TR120006200000000000001001\n'
          ':28C:00001/001\n'
          ':60F:C260901TRY50000,00\n'
          ':61:2609150915CR1423,33NTRFNONREF//TXN77889\n'
          ':86:HAVALE - AHMET YILMAZ A BLOK D:14 EYLUL AIDAT\n'
          ':62F:C260930TRY51423,33\n'
          '-';

      final success = controller.parseBankStatement(mt940);
      expect(success, true);

      expect(controller.reconciliationQueue.length, 1);
      final match = controller.reconciliationQueue.first;

      expect(match.matchedUnitDesc, 'A Blok D:14');
      expect(match.confidenceScore, 100);
      expect(match.transaction.amount, Decimal.parse('1423.33'));
      expect(match.status, 'ONAY_BEKLIYOR');
    });

    test('when file format does not match active bank format then parseBankStatementFile strictly rejects it', () {
      // Default bank is Kuveyt Turk (EXCEL)
      expect(controller.siteBankAccount?.bankCode, 'KUVEYT_TURK');
      expect(controller.siteBankAccount?.statementFormat, 'EXCEL');

      // 1. Upload CSV to EXCEL bank -> Rejected
      final csvBytes = Uint8List.fromList('01.07.2026;TXN1;Ahmet Yilmaz;1423.33;TL'.codeUnits);
      final successCsv = controller.parseBankStatementFile(
        fileName: 'ekstre.csv',
        bytes: csvBytes,
      );
      expect(successCsv, false);
      expect(controller.bankStatementError, contains('Format Reddedildi'));
      expect(controller.bankStatementError, contains('Kuveyt Türk Katılım Bankası'));
      expect(controller.reconciliationQueue, isEmpty);

      // 2. Upload MT940 (.sta) to EXCEL bank -> Rejected
      final staBytes = Uint8List.fromList(':20:START\n:61:260915CR1423,33\n:86:AHMET YILMAZ'.codeUnits);
      final successSta = controller.parseBankStatementFile(
        fileName: 'ekstre.sta',
        bytes: staBytes,
      );
      expect(successSta, false);
      expect(controller.bankStatementError, contains('Format Reddedildi'));
      expect(controller.reconciliationQueue, isEmpty);

      // 3. Upload MT940 text disguised with .xlsx extension -> Rejected
      final fakeXlsxBytes = Uint8List.fromList(':20:FAKE_MT940\n:61:260915CR1423,33\n:86:AHMET YILMAZ'.codeUnits);
      final successFake = controller.parseBankStatementFile(
        fileName: 'fake_ekstre.xlsx',
        bytes: fakeXlsxBytes,
      );
      expect(successFake, false);
      expect(controller.bankStatementError, contains('Format Reddedildi'));
      expect(controller.reconciliationQueue, isEmpty);

      // 4. Change bank to Vakifbank (MT940) and test rejection of Excel/CSV
      controller.configureBankAccount(
        bankCode: 'VAKIFBANK',
        iban: 'TR120001500000000000001001',
        accountHolder: 'Begonya Sitesi Yönetimi',
      );
      expect(controller.siteBankAccount?.statementFormat, 'MT940');

      final successExcelOnMt940 = controller.parseBankStatementFile(
        fileName: 'hesap-ekstresi.xlsx',
        bytes: Uint8List(50),
      );
      expect(successExcelOnMt940, false);
      expect(controller.bankStatementError, contains('Vakıfbank'));
      expect(controller.bankStatementError, contains('SWIFT MT940'));
      expect(controller.reconciliationQueue, isEmpty);
    });

    test('when confirming reconciliation then marks flat as paid and updates collection summary', () {
      const line = 'HAVALE - AHMET YILMAZ A BLOK D:14 EYLUL AIDAT - ₺1.423,33';
      controller.parseBankStatement(line);

      final matchId = controller.reconciliationQueue.first.matchId;
      final initialPaidCount = controller.collectionSummary.paidUnitsCount;

      controller.confirmReconciliation([matchId]);

      // Check match is approved
      final updatedMatch = controller.reconciliationQueue.firstWhere((m) => m.matchId == matchId);
      expect(updatedMatch.status, 'ONAYLANDI');
      expect(updatedMatch.isApproved, true);

      // Check flat A Blok D:14 is marked as paid
      final flat14 = controller.flatsList.firstWhere((f) => f.unitNo == 14 && f.block == 'A');
      expect(flat14.isPaid, true);
      expect(flat14.paidDateStr, 'Banka Ekstresi');

      // Check collection summary incremented
      expect(controller.collectionSummary.paidUnitsCount, initialPaidCount + 1);
    });

    test('when refreshing the live queue then retains imported unmatched transactions', () async {
      final unmatched = ReconciliationQueueItem(
        matchId: 'unmatched-transaction',
        transaction: BankStatementParsedItem(
          transactionId: 'unknown-transfer',
          date: DateTime(2026, 10, 15),
          amount: Decimal.parse('250.00'),
          currency: 'TRY',
          description: 'Unknown sender',
        ),
        confidenceScore: 0,
        amountMatchesBalance: false,
        status: 'ESLESTIRILEMEDI',
      );
      controller.isTestMode = false;
      controller.setReconciliationQueueForTesting([unmatched]);
      expect(controller.isTestMode, isFalse);
      expect(controller.unmatchedBankTransactions, [unmatched]);
      final originalTransport = ApiClient.transport;
      ApiClient.transport = MockClient((_) async => http.Response('[]', 200));
      addTearDown(() => ApiClient.transport = originalTransport);

      await controller.fetchReconciliationQueue('site-1');

      expect(controller.unmatchedBankTransactions, [unmatched]);
    });

    // covers: SC-09-10-06
    testWidgets('BankStatementReconciliationPage renders presets, parses statement, and allows batch confirmation', (tester) async {
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) => MaterialApp(
            home: Scaffold(
              body: BankStatementReconciliationPage(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify title and subtitle
      expect(find.text('Banka Ekstresi & Eşleştirme'), findsOneWidget);
      expect(find.text('Otomatik eşleştirme önerileri', findRichText: true).evaluate().isNotEmpty ||
          find.textContaining('Otomatik eşleştirme').evaluate().isNotEmpty, isTrue);

      // Enter statement line into text field and trigger parse
      await tester.enterText(
        find.byType(TextField),
        'HAVALE - AHMET YILMAZ A BLOK D:14 EYLUL AIDAT - ₺1.423,33',
      );
      await tester.ensureVisible(find.text('Ekstre Ayrıştır & Daireleri Eşleştir'));
      await tester.tap(find.text('Ekstre Ayrıştır & Daireleri Eşleştir'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('A Blok D:14'));
      // Verify parsed match item
      expect(find.text('A Blok D:14'), findsOneWidget);
      expect(find.text('%100 Güven'), findsOneWidget);
      expect(find.text('Onay bekliyor'), findsOneWidget);
      expect(find.textContaining('ONAY_'), findsNothing);

      // Tap on confirmation button in bottom bar
      final confirmButton = find.textContaining('Seçilenleri Onayla');
      expect(confirmButton, findsOneWidget);
      await tester.ensureVisible(confirmButton);
      await tester.pumpAndSettle();
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();

      // Verify confirmation dialog and optional message request are presented
      expect(find.text('Eşleştirme ve Tahsilat Onayı'), findsOneWidget);
      expect(find.text('Sakinlere Bilgilendirme Mesajı Gönder (Opsiyonel)'), findsOneWidget);
      // Off until the manager asks for it (#1778).
      await tester.tap(find.text('Sakinlere Bilgilendirme Mesajı Gönder (Opsiyonel)'));
      await tester.pumpAndSettle();

      // Confirm in dialog
      final dialogConfirmBtn = find.text('Onayla ve Kaydet');
      expect(dialogConfirmBtn, findsOneWidget);
      await tester.ensureVisible(dialogConfirmBtn);
      await tester.pumpAndSettle();
      await tester.tap(dialogConfirmBtn);
      await tester.pumpAndSettle();

      // Verify status transitions to approved and host message is recorded
      expect(find.text('Onaylandı'), findsOneWidget);
      expect(controller.sentHostMessages.length, 1);
      expect(controller.sentHostMessages.first.residentName, 'Ahmet Yılmaz');
    });

    test('when transaction is unmatched, allows manually assigning flat and confirms payment', () {
      // Line with no block or unit info
      const line = '01.07.2026;TXN99;Bilinmeyen Aciklama;1.320,00;TL';
      controller.parseBankStatement(line);

      expect(controller.reconciliationQueue.length, 1);
      final item = controller.reconciliationQueue.first;
      expect(item.confidenceScore, 0);
      expect(item.status, 'ESLESTIRILEMEDI');
      expect(item.matchedUnitDesc, 'Belirlenemedi');

      // Manually assign to B Blok D:3
      controller.manuallyAssignFlatToTransaction(
        matchId: item.matchId,
        block: 'B',
        unitNo: 3,
      );

      final updated = controller.reconciliationQueue.firstWhere((q) => q.matchId == item.matchId);
      expect(updated.confidenceScore, 100);
      expect(updated.status, 'ONAY_BEKLIYOR');
      expect(updated.matchedBlock, 'B');
      expect(updated.matchedUnitNumber, 3);
      expect(updated.matchedUnitDesc, 'B Blok D:3');

      // Confirm reconciliation
      controller.confirmReconciliation([updated.matchId]);
      final confirmed = controller.reconciliationQueue.firstWhere((q) => q.matchId == item.matchId);
      expect(confirmed.status, 'ONAYLANDI');
      expect(confirmed.isApproved, true);

      final flatB3 = controller.flatsList.firstWhere((f) => f.block == 'B' && f.unitNo == 3);
      expect(flatB3.isPaid, false);
      expect(flatB3.amountDue, Decimal.parse('84.67'));
      expect(controller.reconciliationSuccessMessage, contains('₺84,67 açık borç kaldı'));
    });

    testWidgets('BankStatementReconciliationPage displays intermediate breakdown report and filter tabs', (tester) async {
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) => MaterialApp(
            home: Scaffold(
              body: BankStatementReconciliationPage(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Intermediate step report
      expect(find.text('Eşleştirme Analiz Raporu (Ara Adım)'), findsOneWidget);
      expect(find.text('Eşleşen Daireler'), findsOneWidget);
      expect(find.text('Eşleşemeyen'), findsOneWidget);
      expect(find.text('Gider / Masraf'), findsOneWidget);

      // Filter tabs
      expect(find.textContaining('Eşleşenler'), findsOneWidget);
      expect(find.textContaining('Eşleşmeyenler'), findsOneWidget);
    });

    test('when a new transaction belongs to an already paid flat then offers it as ONAY_BEKLIYOR for open debt or advance', () {
      // Selim Ak (A Blok D:1) is already paid in initial seeded data
      final flatA1 = controller.flatsList.firstWhere((f) => f.block == 'A' && f.unitNo == 1);
      expect(flatA1.isPaid, true);
      final initialAdvance = flatA1.advanceBalance;

      const line = 'HAVALE - SELIM AK A BLOK D:1 AIDAT ODEMESI - ₺1.250,00';
      controller.parseBankStatement(line);

      expect(controller.reconciliationQueue.length, 1);
      final item = controller.reconciliationQueue.first;

      expect(item.matchedUnitDesc, 'A Blok D:1');
      expect(item.status, 'ONAY_BEKLIYOR');
      expect(item.isAlreadyUploaded, false);
      expect(item.outstandingBalance, Decimal.zero);
      expect(item.notes, contains('Seçili dönemde açık aidat borcu bulunmuyor'));
      // covers: SC-09-10-92
      expect(item.notes, contains('Mevcut Borç tüm dönemleri kapsar'));

      final pendingCount = controller.reconciliationQueue.where((q) => q.isPendingApproval).length;
      expect(pendingCount, 1);

      controller.confirmReconciliation([item.matchId]);
      final updatedA1 = controller.flatsList.firstWhere((f) => f.block == 'A' && f.unitNo == 1);
      expect(updatedA1.advanceBalance, initialAdvance + Decimal.parse('1250.00'));
    });

    // covers: SC-09-10-26
    test('when the exact same free-form transaction is confirmed and uploaded again then flags it as ZATEN_YUKLENDI', () {
      // First statement: A Blok D:14 (Ahmet Yilmaz) is pending
      const line1 = 'HAVALE - AHMET YILMAZ A BLOK D:14 EYLUL AIDAT - ₺1.423,33';
      controller.parseBankStatement(line1);

      expect(controller.reconciliationQueue.length, 1);
      final firstMatch = controller.reconciliationQueue.first;
      expect(firstMatch.status, 'ONAY_BEKLIYOR');

      // Manager confirms the payment
      controller.confirmReconciliation([firstMatch.matchId]);
      expect(controller.reconciliationQueue.first.isApproved, true);

      // Re-uploading the exact same line produces the same AUTO-* transaction id
      const line2 = 'HAVALE - AHMET YILMAZ A BLOK D:14 EYLUL AIDAT - ₺1.423,33';
      controller.parseBankStatement(line2);

      expect(controller.reconciliationQueue.length, 1);
      final secondMatch = controller.reconciliationQueue.first;
      expect(secondMatch.status, 'ZATEN_YUKLENDI');
      expect(secondMatch.isAlreadyUploaded, true);
      expect(secondMatch.notes, contains('Daha önce zaten yüklenmiş işlem'));
    });

    // covers: SC-09-10-26
    test('after approving a flat transfer, a second transfer with a new reference is offered and booked while re-uploading the first reference is refused', () async {
      // Regression for #1969 (T1-11)
      controller.configureBankAccount(
        bankCode: 'GARANTI_BBVA',
        iban: 'TR120006200000000000001001',
        accountHolder: 'Begonya Sitesi Yönetimi',
      );
      const firstCsv = 'Tarih;Referans;Açıklama;Tutar\n'
          '18.11.2026;REF9100;A BLOK D:14 AHMET YILMAZ;1.423,33\n';
      expect(
        controller.parseBankStatementFile(
          fileName: 'ekstre1.csv',
          bytes: Uint8List.fromList(utf8.encode(firstCsv)),
        ),
        true,
      );
      final first = controller.reconciliationQueue.single;
      expect(first.status, 'ONAY_BEKLIYOR');
      expect(await controller.confirmReconciliation([first.matchId]), true);

      // Second, different transfer for the same flat immediately after approval (no reload)
      const secondCsv = 'Tarih;Referans;Açıklama;Tutar\n'
          '19.11.2026;REF9101;A BLOK D:14 AHMET YILMAZ;1.520,00\n';
      expect(
        controller.parseBankStatementFile(
          fileName: 'ekstre2.csv',
          bytes: Uint8List.fromList(utf8.encode(secondCsv)),
        ),
        true,
      );
      final second = controller.reconciliationQueue.single;
      expect(second.transaction.transactionId, 'REF9101');
      expect(second.matchedUnitDesc, 'A Blok D:14');
      expect(second.status, 'ONAY_BEKLIYOR');
      expect(second.isAlreadyUploaded, false);
      expect(second.outstandingBalance, Decimal.zero);
      expect(second.amountMatchesBalance, false);

      expect(await controller.confirmReconciliation([second.matchId]), true);
      final flat14 = controller.flatsList.firstWhere((f) => f.block == 'A' && f.unitNo == 14);
      expect(flat14.advanceBalance, Decimal.parse('1520.00'));

      // Re-uploading the first transaction reference is still refused
      expect(
        controller.parseBankStatementFile(
          fileName: 'ekstre1-retry.csv',
          bytes: Uint8List.fromList(utf8.encode(firstCsv)),
        ),
        true,
      );
      final duplicate = controller.reconciliationQueue.single;
      expect(duplicate.transaction.transactionId, 'REF9100');
      expect(duplicate.status, 'ZATEN_YUKLENDI');
      expect(duplicate.isAlreadyUploaded, true);
    });

    // covers: SC-09-10-26
    test('new transfer for a flat stays approvable after switching Aidat month picker to a paid month, and approved reference stays refused across months', () async {
      // Regression for #1969 (T5-16)
      controller.setFlatsForTesting(controller.flatsList);
      controller.configureBankAccount(
        bankCode: 'GARANTI_BBVA',
        iban: 'TR120006200000000000001001',
        accountHolder: 'Begonya Sitesi Yönetimi',
      );

      // Select a paid month where A Blok D:1 is marked paid with a paidDateStr
      controller.setSelectedDuesMonth('Ağustos 2026');
      final augD1 = controller.flatsList.firstWhere((f) => f.block == 'A' && f.unitNo == 1);
      expect(augD1.isPaid, true);
      expect(augD1.paidDateStr, '12 Ağu');

      const csv1 = 'Tarih;Referans;Açıklama;Tutar\n'
          '15.11.2026;REF-AUG-D1;A BLOK D:1 SELIM AK;1.250,00\n';
      expect(
        controller.parseBankStatementFile(
          fileName: 'aug.csv',
          bytes: Uint8List.fromList(utf8.encode(csv1)),
        ),
        true,
      );
      final first = controller.reconciliationQueue.single;
      expect(first.status, 'ONAY_BEKLIYOR');
      expect(first.isAlreadyUploaded, false);
      expect(first.outstandingBalance, Decimal.zero);
      expect(await controller.confirmReconciliation([first.matchId]), true);

      // Switch to another month where D:1 is also marked paid and verify:
      // 1) a new transfer reference is offered, 2) the already approved reference is refused.
      controller.setSelectedDuesMonth('Ekim 2026');
      const csv2 = 'Tarih;Referans;Açıklama;Tutar\n'
          '16.11.2026;REF-OCT-D1;A BLOK D:1 SELIM AK;1.250,00\n'
          '15.11.2026;REF-AUG-D1;A BLOK D:1 SELIM AK;1.250,00\n';
      expect(
        controller.parseBankStatementFile(
          fileName: 'oct.csv',
          bytes: Uint8List.fromList(utf8.encode(csv2)),
        ),
        true,
      );
      final items = controller.reconciliationQueue;
      expect(items.length, 2);
      final newTransfer = items.firstWhere((i) => i.transaction.transactionId == 'REF-OCT-D1');
      final repeatedTransfer = items.firstWhere((i) => i.transaction.transactionId == 'REF-AUG-D1');
      expect(newTransfer.status, 'ONAY_BEKLIYOR');
      expect(newTransfer.isAlreadyUploaded, false);
      expect(repeatedTransfer.status, 'ZATEN_YUKLENDI');
      expect(repeatedTransfer.isAlreadyUploaded, true);
    });

    test('when confirming reconciliation with optional message then records host notification message', () {
      const line = 'HAVALE - AHMET YILMAZ A BLOK D:14 EYLUL AIDAT - ₺1.423,33';
      controller.parseBankStatement(line);

      final matchId = controller.reconciliationQueue.first.matchId;
      expect(controller.sentHostMessages, isEmpty);

      const customMsg = 'Sayın Ahmet Yılmaz, Eylül ayı aidatınız tahsil edilmiştir.';
      controller.confirmReconciliation([matchId], optionalHostMessage: customMsg);

      expect(controller.sentHostMessages.length, 1);
      final sent = controller.sentHostMessages.first;
      expect(sent.residentName, 'Ahmet Yılmaz');
      expect(sent.block, 'A');
      expect(sent.unitNo, 14);
      expect(sent.amount, Decimal.parse('1423.33'));
      expect(sent.messageText, customMsg);
      expect(controller.reconciliationSuccessMessage, isNot(contains('mesajı iletildi')));
    });

    // covers: SC-11-09-06
    testWidgets('when matching host in ManualUnitAssignmentPage, requires confirmation and optional message request', (tester) async {
      const line = '01.07.2026;TXN99;Bilinmeyen Aciklama;1.320,00;TL';
      controller.parseBankStatement(line);
      final item = controller.reconciliationQueue.first;

      ManualAssignmentResult? assignmentResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  assignmentResult = await Navigator.push<ManualAssignmentResult>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ManualUnitAssignmentPage(
                        item: item,
                        flats: controller.flatsList,
                      ),
                    ),
                  );
                },
                child: const Text('Open Assignment'),
              ),
            ),
          ),
        ),
      );

      // Open page
      await tester.ensureVisible(find.text('Open Assignment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Assignment'));
      await tester.pumpAndSettle();

      expect(find.text('Manuel Daire Eşleştirme'), findsOneWidget);

      // Tap on a flat to match (e.g. B Blok D:3)
      final flatCard = find.text('B Blok D:3');
      expect(flatCard, findsOneWidget);
      await tester.ensureVisible(flatCard);
      await tester.pumpAndSettle();
      await tester.tap(flatCard);
      await tester.pumpAndSettle();

      // Verify confirmation dialog and optional message request appear
      expect(find.text('Ödeme Eşleştirme Onayı'), findsOneWidget);
      expect(find.text('Sakine Bilgilendirme Mesajı Gönder (Opsiyonel)'), findsOneWidget);
      // A money message is sent only when the manager asks for it (#1778).
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .last
            .value,
        isFalse,
      );

      // Ask for the message, which is off by default.
      await tester.ensureVisible(find.text('Sakine Bilgilendirme Mesajı Gönder (Opsiyonel)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sakine Bilgilendirme Mesajı Gönder (Opsiyonel)'));
      await tester.pumpAndSettle();

      // Confirm match
      final confirmBtn = find.text('Eşleştirmeyi Onayla');
      expect(confirmBtn, findsOneWidget);
      await tester.ensureVisible(confirmBtn);
      await tester.pumpAndSettle();
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      // Verify result was returned with optional message enabled
      expect(assignmentResult, isNotNull);
      expect(assignmentResult!.flat.flatDesc, 'B Blok D:3');
      expect(assignmentResult!.sendOptionalMessage, true);
      expect(assignmentResult!.optionalMessageText, contains('aidat ödemeniz'));
    });

    test('a site without a bank account reads as none, not an error', () async {
      final previous = ApiClient.transport;
      addTearDown(() => ApiClient.transport = previous);
      ApiClient.transport = MockClient(
        (request) async => http.Response('null', 200),
      );

      expect(await ApiReconciliationRepository().bankAccount('site-1'), isNull);
    });

    test('fetchBankAccount loads site bank account from API and sets siteBankAccount', () async {
      final previous = ApiClient.transport;
      addTearDown(() => ApiClient.transport = previous);

      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/site-admin/bank-account/site-1') {
          return http.Response(
            json.encode({
              'id': '1',
              'site_id': 'site-1',
              'bank_code': 'KUVEYT_TURK',
              'bank_name': 'Kuveyt Türk Katılım Bankası',
              'iban': 'TR620020500009863791600001',
              'account_holder': 'Begonya Sitesi Yönetimi',
              'statement_format': 'EXCEL',
              'is_active': true,
              'configured_by': 'usr-1',
              'updated_at': '2026-11-01T10:00:00Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final testController = DashboardController(startAuthenticated: true, isTestMode: false);
      expect(testController.siteBankAccount, isNull);

      await testController.fetchBankAccount('site-1');
      expect(testController.siteBankAccount, isNotNull);
      expect(testController.siteBankAccount!.bankCode, 'KUVEYT_TURK');
      expect(testController.siteBankAccount!.statementFormat, 'EXCEL');

      // Now verifying that format rejection works with the loaded account:
      final staBytes = Uint8List.fromList(':20:START\n:61:260915CR1423,33\n:86:AHMET YILMAZ'.codeUnits);
      final success = testController.parseBankStatementFile(
        fileName: 'ekstre.sta',
        bytes: staBytes,
      );
      expect(success, false);
      expect(testController.bankStatementError, contains('Format Reddedildi'));
      expect(testController.bankStatementError, contains('Kuveyt Türk Katılım Bankası'));
    });

    testWidgets('ReconciliationAccountSection shows empty state and add action when no bank account is configured', (tester) async {
      for (final isTestMode in [false, true]) {
        final emptyController = DashboardController(
          startAuthenticated: true,
          isTestMode: isTestMode,
        );
        expect(emptyController.siteBankAccount, isNull);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ReconciliationAccountSection(controller: emptyController),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Banka Hesabı Tanımlanmadı'), findsOneWidget);
        expect(find.text('Banka Hesabı Ekle'), findsOneWidget);
        expect(find.textContaining('Format:'), findsNothing);
        expect(find.textContaining('IBAN:'), findsNothing);
        expect(find.textContaining('Yönetimi'), findsNothing);
        expect(find.text('Değiştir'), findsNothing);

        await tester.tap(find.byKey(const Key('reconciliation_add_bank_account_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Site Banka Hesabı Tanımla'), findsOneWidget);
        expect(find.text('TR190020500009863791600001'), findsNothing);

        await tester.tap(find.text('Vazgeç'));
        await tester.pumpAndSettle();
      }
    });

    // covers: SC-09-10-25
    testWidgets('partial payment approval toast states applied debt and open balance, never borç kapatıldı (#1971)', (tester) async {
      final previous = ApiClient.transport;
      addTearDown(() => ApiClient.transport = previous);
      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/bank/statements/confirm-reconciliation') {
          return http.Response.bytes(
            utf8.encode(json.encode({
              'confirmed_count': 1,
              'total_amount_cleared': '1250.50',
              'total_debt_applied': '1250.50',
              'total_remaining_debt': '18.76',
              'total_advance_credited': '0.00',
              'updated_unit_ids': ['d-14'],
              'confirmed_matches': [],
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(request.url.path.endsWith('/overview') ? '{}' : '[]', 200);
      });

      final netController = DashboardController(startAuthenticated: true, isTestMode: false);
      netController.loadTestFixtures();
      netController.isTestMode = false;
      netController.switchSessionRole(UserRole.siteManager);
      netController.parseBankStatement('HAVALE - AHMET YILMAZ A BLOK D:14 - ₺1.250,50');
      addTearDown(netController.dispose);

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: netController,
          builder: (context, _) => MaterialApp(
            home: Scaffold(
              body: BankStatementReconciliationPage(controller: netController),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final confirmButton = find.textContaining('Seçilenleri Onayla');
      await tester.ensureVisible(confirmButton);
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();

      final dialogConfirmBtn = find.text('Onayla ve Kaydet');
      await tester.ensureVisible(dialogConfirmBtn);
      await tester.tap(dialogConfirmBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('₺1.250,50 borca işlendi'), findsOneWidget);
      expect(find.textContaining('₺18,76 açık borç kaldı'), findsOneWidget);
      expect(find.textContaining('borç kapatıldı'), findsNothing);
    });

    test('CSV Referans column is used as transactionId and missing references get stable non-colliding IDs', () {
      const csv1 = 'Tarih;Referans;Açıklama;Tutar\n'
          '15.11.2026;TXN-20261115-001;A BLOK D:14 AHMET YILMAZ;1.500,00\n'
          '15.11.2026;;B BLOK D:3 FATMA DEMIR;1.200,00\n'
          '15.11.2026;;B BLOK D:3 FATMA DEMIR;1.200,00\n';
      const csv2 = 'Tarih;Referans;Açıklama;Tutar\n'
          '16.11.2026;;B BLOK D:3 FATMA DEMIR;1.200,00\n';

      final rows1a = BankFileParser.parseText(csv1);
      final rows1b = BankFileParser.parseText(csv1);
      final rows2 = BankFileParser.parseText(csv2);

      expect(rows1a.length, 3);
      expect(rows1a[0].rawId, 'TXN-20261115-001');
      expect(rows1a[1].rawId, isNotEmpty);
      expect(rows1a[1].rawId, isNot('TXN-2'));
      // Identical rows without reference in one file get distinct occurrence-suffixed IDs
      expect(rows1a[2].rawId, '${rows1a[1].rawId}-2');
      // Stable across re-import of the same file
      expect(rows1a[1].rawId, rows1b[1].rawId);
      expect(rows1a[2].rawId, rows1b[2].rawId);
      // Cannot collide with a row from another statement
      expect(rows1a[1].rawId, isNot(rows2[0].rawId));
    });

    test('every parsed row across statement formats receives a non-empty deterministic transaction id', () {
      // 1. Free-form lines -> deterministic AUTO-* ids
      const freeForm = 'HAVALE - AHMET YILMAZ A BLOK D:14 EYLUL AIDAT - ₺1.423,33\n'
          'HAVALE - SELIM AK A BLOK D:1 AIDAT ODEMESI - ₺1.250,00\n';
      final freeA = BankFileParser.parseText(freeForm);
      final freeB = BankFileParser.parseText(freeForm);
      expect(freeA, hasLength(2));
      for (var i = 0; i < freeA.length; i++) {
        expect(freeA[i].rawId, isNotEmpty);
        expect(freeA[i].rawId, startsWith('AUTO-'));
        expect(freeA[i].rawId, freeB[i].rawId);
      }
      expect(freeA[0].rawId, isNot(freeA[1].rawId));

      // 2. Unlabelled delimited line without reference -> deterministic AUTO-* id
      const unlabelled = '15.11.2026;B BLOK D:3 FATMA DEMIR;1.200,00\n';
      final unlabelledA = BankFileParser.parseText(unlabelled);
      final unlabelledB = BankFileParser.parseText(unlabelled);
      expect(unlabelledA.single.rawId, isNotEmpty);
      expect(unlabelledA.single.rawId, startsWith('AUTO-'));
      expect(unlabelledA.single.rawId, unlabelledB.single.rawId);

      // 3. MT940 line without //reference -> deterministic AUTO-* id
      const mt940NoRef = ':20:START\n'
          ':61:261118C1423,33NTRFNONREF\n'
          ':86:HAVALE - AHMET YILMAZ A BLOK D:14 AIDAT\n'
          '-';
      final mt940A = BankFileParser.parseText(mt940NoRef);
      final mt940B = BankFileParser.parseText(mt940NoRef);
      expect(mt940A.single.rawId, isNotEmpty);
      expect(mt940A.single.rawId, startsWith('AUTO-'));
      expect(mt940A.single.rawId, mt940B.single.rawId);

      // 4. XLSX row with empty reference column -> deterministic KT-<row> id
      String cell(String ref, String text) =>
          '<c r="$ref" t="inlineStr"><is><t>$text</t></is></c>';
      final sheet = '<worksheet><sheetData><row r="17"><c r="A17" s="1"/>'
          '${cell('B17', '24.12.2026')}${cell('C17', '')}'
          '${cell('D17', 'A BLOK D:14 AHMET YILMAZ')}${cell('E17', '1.423,33')}'
          '</row></sheetData></worksheet>';
      final sheetBytes = utf8.encode(sheet);
      final archive = Archive()
        ..addFile(ArchiveFile('xl/worksheets/sheet1.xml', sheetBytes.length, sheetBytes));
      final xlsxBytes = ZipEncoder().encodeBytes(archive);
      final xlsxA = BankFileParser.parseBytes(fileName: 'ekstre.xlsx', bytes: xlsxBytes);
      final xlsxB = BankFileParser.parseBytes(fileName: 'ekstre.xlsx', bytes: xlsxBytes);
      expect(xlsxA.single.rawId, 'KT-17');
      expect(xlsxB.single.rawId, 'KT-17');

      // 5. Queue construction preserves non-empty deterministic ids for duplicate protection
      controller.parseBankStatement(freeForm);
      expect(controller.reconciliationQueue, hasLength(2));
      for (var i = 0; i < freeA.length; i++) {
        expect(controller.reconciliationQueue[i].transaction.transactionId, freeA[i].rawId);
      }
    });

    test('repeat within a CSV batch marks second row as duplicate and excludes it from pending count and total', () async {
      controller.configureBankAccount(
        bankCode: 'GARANTI_BBVA',
        iban: 'TR120006200000000000001001',
        accountHolder: 'Begonya Sitesi Yönetimi',
      );
      const csv = 'Tarih;Referans;Açıklama;Tutar\n'
          '15.11.2026;TXN-20261115-001;A BLOK D:14 AHMET YILMAZ;1.423,33\n'
          '15.11.2026;TXN-20261115-001;A BLOK D:14 AHMET YILMAZ;1.423,33\n';

      final ok = controller.parseBankStatementFile(
        fileName: 'ekstre.csv',
        bytes: Uint8List.fromList(utf8.encode(csv)),
      );
      expect(ok, true);
      expect(controller.reconciliationQueue.length, 2);

      final pending = controller.reconciliationQueue.where((q) => q.isPendingApproval).toList();
      final duplicates = controller.reconciliationQueue.where((q) => q.isAlreadyUploaded).toList();
      expect(pending.length, 1);
      expect(pending.first.transaction.transactionId, 'TXN-20261115-001');
      expect(duplicates.length, 1);
      expect(duplicates.first.transaction.transactionId, 'TXN-20261115-001');

      final pendingTotal = pending.fold<Decimal>(Decimal.zero, (s, i) => s + i.transaction.amount);
      expect(pendingTotal, Decimal.parse('1423.33'));

      final confirmed = await controller.confirmReconciliation(pending.map((m) => m.matchId).toList());
      expect(confirmed, true);
      expect(controller.reconciliationQueue.where((q) => q.isApproved).length, 1);
    });

    test('re-import after reload marks already recorded transaction as already uploaded, while a second statement with a different first row is pending', () async {
      final previous = ApiClient.transport;
      addTearDown(() => ApiClient.transport = previous);

      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/bank/statements/reconciliation-queue') {
          return http.Response(
            json.encode([
              {
                'match_id': 'MATCH-OLD-1',
                'site_id': 'site-1',
                'transaction': {
                  'transaction_id': 'TXN-20261115-001',
                  'date': '2026-11-15',
                  'amount': '1423.33',
                  'currency': 'TRY',
                  'description': 'A BLOK D:14 AHMET YILMAZ',
                },
                'matched_unit_id': 'd-14',
                'matched_block': 'A',
                'matched_unit_number': 14,
                'matched_resident_name': 'Ahmet Yılmaz',
                'confidence_score': 100,
                'amount_matches_balance': true,
                'status': 'APPROVED',
                'status_code': 'ONAYLANDI',
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path == '/api/v1/bank/statements/confirm-reconciliation') {
          return http.Response(json.encode({'confirmed_count': 1}), 200);
        }
        return http.Response('{}', 200);
      });

      final reloadController = DashboardController(startAuthenticated: true, isTestMode: false);
      reloadController.loadTestFixtures();
      reloadController.isTestMode = false;
      reloadController.switchSessionRole(UserRole.siteManager);
      reloadController.configureBankAccount(
        bankCode: 'GARANTI_BBVA',
        iban: 'TR120006200000000000001001',
        accountHolder: 'Begonya Sitesi Yönetimi',
      );

      // Simulate reload fetching persisted queue
      await reloadController.fetchReconciliationQueue('site-1');

      // Re-importing the first statement marks TXN-20261115-001 as already uploaded
      const firstCsv = 'Tarih;Referans;Açıklama;Tutar\n'
          '15.11.2026;TXN-20261115-001;A BLOK D:14 AHMET YILMAZ;1.423,33\n';
      reloadController.parseBankStatementFile(
        fileName: 'ekstre1.csv',
        bytes: Uint8List.fromList(utf8.encode(firstCsv)),
      );
      expect(reloadController.reconciliationQueue.single.isAlreadyUploaded, true);
      expect(reloadController.reconciliationQueue.single.isPendingApproval, false);

      // Importing a second statement with a different first row offers it as pending
      const secondCsv = 'Tarih;Referans;Açıklama;Tutar\n'
          '16.11.2026;TXN-20261116-001;B BLOK D:3 FATMA DEMIR;1.500,00\n';
      reloadController.parseBankStatementFile(
        fileName: 'ekstre2.csv',
        bytes: Uint8List.fromList(utf8.encode(secondCsv)),
      );
      expect(reloadController.reconciliationQueue.single.transaction.transactionId, 'TXN-20261116-001');
      expect(reloadController.reconciliationQueue.single.isPendingApproval, true);
    });

    test('confirmReconciliation returns false when backend rejects with 409', () async {
      final previous = ApiClient.transport;
      addTearDown(() => ApiClient.transport = previous);

      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/bank/statements/confirm-reconciliation') {
          return http.Response('Conflict: idempotency key mismatch', 409);
        }
        return http.Response('{}', 200);
      });

      final netController = DashboardController(startAuthenticated: true, isTestMode: false);
      netController.loadTestFixtures();
      netController.isTestMode = false;
      netController.switchSessionRole(UserRole.siteManager);
      netController.configureBankAccount(
        bankCode: 'GARANTI_BBVA',
        iban: 'TR120006200000000000001001',
        accountHolder: 'Begonya Sitesi Yönetimi',
      );
      const csv = 'Tarih;Referans;Açıklama;Tutar\n'
          '16.11.2026;TXN-20261116-001;A BLOK D:14 AHMET YILMAZ;1.423,33\n';
      netController.parseBankStatementFile(
        fileName: 'ekstre.csv',
        bytes: Uint8List.fromList(utf8.encode(csv)),
      );
      final matchId = netController.reconciliationQueue.single.matchId;

      final ok = await netController.confirmReconciliation([matchId]);
      expect(ok, false);
      expect(netController.reconciliationQueue.single.isPendingApproval, true);
    });

    DashboardController onlineController(http.Response Function() confirm) {
      final previous = ApiClient.transport;
      addTearDown(() => ApiClient.transport = previous);
      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/bank/statements/confirm-reconciliation') {
          return confirm();
        }
        return http.Response('', 404);
      });
      final c = DashboardController(startAuthenticated: true, isTestMode: false);
      c.loadTestFixtures();
      c.configureBankAccount(
        bankCode: 'GARANTI_BBVA',
        iban: 'TR120006200000000000001001',
        accountHolder: 'Begonya Sitesi Yönetimi',
      );
      c.isTestMode = false;
      c.switchSessionRole(UserRole.siteManager);
      c.parseBankStatementFile(
        fileName: 'ekstre.csv',
        bytes: Uint8List.fromList(utf8.encode(
          'Tarih;Referans;Açıklama;Tutar\n'
          '16.11.2026;TXN-1824;BILINMEYEN GONDERICI;250,00\n',
        )),
      );
      return c;
    }

    // covers: SC-09-10-20
    test('a refused manual assignment keeps the line unmatched and gives the reason (#1824)', () async {
      final c = onlineController(
        () => http.Response('Statement line x was not settled: duplicate', 409),
      );
      final item = c.reconciliationQueue.single;
      final flat = c.flatsList.first;

      final ok = await c.assignAndConfirmTransaction(
        item: item,
        block: flat.block,
        unitNo: flat.unitNo,
      );

      expect(ok, false);
      final after = c.reconciliationQueue.single;
      expect(after.status, item.status);
      expect(after.matchedUnitNumber, item.matchedUnitNumber);
      expect(c.reconciliationController.confirmationError, contains('mükerrer'));
      expect(c.reconciliationController.confirmationError, isNot(contains('duplicate')));
      expect(c.reconciliationController.confirmationError, isNot(contains('Statement line')));
      expect(c.reconciliationSuccessMessage, isNull);
    });

    // covers: SC-07-02-11
    test('a 422 missing-unit refusal is localized to Turkish without raw server text (#1970)', () async {
      final c = onlineController(
        () => http.Response('Match MATCH-REF-AUD5-001 has no valid unit assignment', 422),
      );
      final r = c.reconciliationController;

      final ok = await r.submitConfirmation(
        siteId: 'site-1',
        matchIds: const ['MATCH-REF-AUD5-001'],
        matches: const [],
        rememberSenderIban: false,
        settlesOwnerCapitalDues: false,
      );

      expect(ok, false);
      expect(r.confirmationError, contains('daireyle eşleşmiyor'));
      expect(r.confirmationError, isNot(contains('Sunucu yanıtı')));
      expect(r.confirmationError, isNot(contains('has no valid')));
    });

    test('an unknown English confirmation refusal never leaks raw English text (#1970)', () async {
      final c = onlineController(
        () => http.Response('Unexpected internal validation failure occurred', 422),
      );
      final r = c.reconciliationController;

      final ok = await r.submitConfirmation(
        siteId: 'site-1',
        matchIds: const ['m-1'],
        matches: const [],
        rememberSenderIban: false,
        settlesOwnerCapitalDues: false,
      );

      expect(ok, false);
      expect(r.confirmationError, contains('Onaylanamadı.'));
      expect(r.confirmationError, isNot(contains('Unexpected')));
      expect(r.confirmationError, isNot(contains('Sunucu yanıtı')));
    });

    // covers: SC-07-02-11
    testWidgets('BankStatementReconciliationPage treats a unit-less pending row as unmatched (#1970)', (tester) async {
      final previous = ApiClient.transport;
      addTearDown(() => ApiClient.transport = previous);
      ApiClient.transport = MockClient((request) async {
        if (request.url.path == '/api/v1/bank/statements/reconciliation-queue') {
          return http.Response.bytes(
            utf8.encode(json.encode([
              {
                'match_id': 'MATCH-REF-AUD5-001',
                'site_id': 'site-1',
                'transaction': {
                  'transaction_id': 'REF-AUD5-001',
                  'date': '2026-11-18',
                  'amount': '1500.00',
                  'currency': 'TRY',
                  'description': 'Ayşe Kaya aidat',
                },
                'matched_unit_id': null,
                'matched_block': null,
                'matched_unit_number': null,
                'matched_resident_name': 'Ayşe Kaya',
                'confidence_score': 70,
                'amount_matches_balance': false,
                'status': 'PENDING_APPROVAL',
                'status_code': 'ONAY_BEKLIYOR',
              },
            ])),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('', 404);
      });
      final c = DashboardController(startAuthenticated: true, isTestMode: false);
      c.loadTestFixtures();
      c.isTestMode = false;
      c.switchSessionRole(UserRole.siteManager);

      await tester.pumpWidget(
        MaterialApp(
          home: BankStatementReconciliationPage(controller: c),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ayşe Kaya aidat'), findsOneWidget);
      expect(find.text('Daire Bulunamadı'), findsNWidgets(3));
      expect(find.text('Eşleştirilemedi'), findsNWidgets(3));
      expect(find.text('Daire Seç & Eşle'), findsNWidgets(3));
      expect(find.text('Eşleşmeyenler (3)'), findsOneWidget);
      expect(find.text('Eşleşenler (1)'), findsOneWidget);
      expect(find.byType(Checkbox), findsOneWidget);
      expect(find.textContaining('2.215'), findsNothing);
    });

    // covers: SC-09-10-22
    test('a partly settled batch reports who was notified, from structured fields', () async {
      final c = onlineController(
        () => http.Response.bytes(
          utf8.encode(json.encode({
            'error': {
              'code': 'BATCH_PARTLY_SETTLED',
              'message': 'Reworded server text.',
              'details': {
                'settled_count': 1,
                'notification_summary': '1 kişiye uygulama bildirimi gönderildi.',
              },
            },
          })),
          400,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );
      final r = c.reconciliationController;

      final ok = await r.submitConfirmation(
        siteId: 'site-1',
        matchIds: const ['m-1', 'm-2'],
        matches: const [],
        rememberSenderIban: false,
        settlesOwnerCapitalDues: false,
      );

      expect(ok, false);
      expect(r.confirmationPartlySettled, true);
      expect(r.confirmationError, contains('1 kişiye uygulama bildirimi gönderildi.'));
    });

    // covers: SC-09-10-21
    test('the approval banner only repeats what the server says was sent (#1826)', () async {
      final c = onlineController(
        () => http.Response.bytes(
          utf8.encode(json.encode({
            'notification_summary': '1 kişiye bildirim ulaştırılamadı.',
          })),
          200,
        ),
      );
      final flat = c.flatsList.first;
      final ok = await c.assignAndConfirmTransaction(
        item: c.reconciliationQueue.single,
        block: flat.block,
        unitNo: flat.unitNo,
        optionalHostMessage: 'Ödemeniz alındı.',
      );

      expect(ok, true);
      expect(c.reconciliationSuccessMessage, contains('1 kişiye bildirim ulaştırılamadı.'));
      expect(c.reconciliationSuccessMessage, isNot(contains('iletildi')));
    });

    test('confirmation toast reports applied, open, and advance amounts from confirm response (#1971)', () async {
      Future<String?> runWithResponse(Map<String, Object?> payload) async {
        final c = onlineController(
          () => http.Response.bytes(
            utf8.encode(json.encode(payload)),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        );
        final flat = c.flatsList.first;
        final ok = await c.assignAndConfirmTransaction(
          item: c.reconciliationQueue.single,
          block: flat.block,
          unitNo: flat.unitNo,
        );
        expect(ok, isTrue);
        return c.reconciliationSuccessMessage;
      }

      final overpay = await runWithResponse({
        'total_amount_cleared': '1500.00',
        'total_debt_applied': '1269.26',
        'total_remaining_debt': '0.00',
        'total_advance_credited': '230.74',
      });
      expect(overpay, contains('₺1.269,26 borca işlendi ve borç kapatıldı'));
      expect(overpay, contains('₺230,74 avans bakiyesine aktarıldı'));

      final advanceOnly = await runWithResponse({
        'total_amount_cleared': '400.00',
        'total_debt_applied': '0.00',
        'total_remaining_debt': '0.00',
        'total_advance_credited': '400.00',
      });
      expect(advanceOnly, contains('₺400,00 avans bakiyesine aktarıldı'));
      expect(advanceOnly, isNot(contains('borç kapatıldı')));

      final mixedBatch = await runWithResponse({
        'total_amount_cleared': '1650.50',
        'total_debt_applied': '1250.50',
        'total_remaining_debt': '18.76',
        'total_advance_credited': '400.00',
      });
      expect(mixedBatch, contains('₺1.250,50 borca işlendi'));
      expect(mixedBatch, contains('₺18,76 açık borç kaldı'));
      expect(mixedBatch, contains('₺400,00 avans bakiyesine aktarıldı'));
      expect(mixedBatch, isNot(contains('borç kapatıldı')));

      final omittedBreakdown = await runWithResponse({
        'total_amount_cleared': '1250.50',
      });
      expect(omittedBreakdown, '₺1.250,50 tutarındaki banka aidat transferi onaylandı.');
      expect(omittedBreakdown, isNot(contains('borç kapatıldı')));
    });

    test('in test mode, partial payment leaves flat open and reports remaining debt in toast (#1971)', () async {
      // A Blok D:14 owes 1423.33 in test fixtures; paying 1000.00 leaves 423.33 open.
      controller.parseBankStatement('HAVALE - AHMET YILMAZ A BLOK D:14 - ₺1.000,00');
      final matchId = controller.reconciliationQueue.single.matchId;

      final ok = await controller.confirmReconciliation([matchId]);
      expect(ok, isTrue);

      final flat14 = controller.flatsList.firstWhere((f) => f.block == 'A' && f.unitNo == 14);
      expect(flat14.isPaid, isFalse);
      expect(flat14.amountDue, Decimal.parse('423.33'));
      expect(controller.reconciliationSuccessMessage, contains('₺1.000,00 borca işlendi'));
      expect(controller.reconciliationSuccessMessage, contains('₺423,33 açık borç kaldı'));
      expect(controller.reconciliationSuccessMessage, isNot(contains('borç kapatıldı')));
    });
  });
}
