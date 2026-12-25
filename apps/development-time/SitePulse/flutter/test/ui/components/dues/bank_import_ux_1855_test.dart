@Tags(['ui', 'finance'])
library;

import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/bank_statement_reconciliation_page.dart';
import 'package:sitepulse/ui/components/dues/dues_statement_import.dart';
import 'package:sitepulse/ui/components/dues/import_summary_review_dialog.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_data/data/repositories/api_reconciliation_repository.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../test_fixtures.dart';

class _FakeBankAccountRepo extends ApiReconciliationRepository {
  SiteBankAccount? accountToReturn;

  _FakeBankAccountRepo(this.accountToReturn);

  @override
  Future<SiteBankAccount?> bankAccount(String siteId) async => accountToReturn;
}

void main() {
  group('Issue #1855 bank import UX', () {
    late DashboardController controller;

    setUp(() {
      controller = DashboardController(startAuthenticated: true);
      controller.loadTestFixtures();
      controller.switchSessionRole(UserRole.siteManager);
    });

    testWidgets(
      'import sheet shows active bank, its accepted extension, change link, and paste option',
      (tester) async {
        // Default fixture account is Kuveyt Türk (EXCEL / .xlsx)
        expect(controller.siteBankAccount?.bankCode, 'KUVEYT_TURK');

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () =>
                      showStatementImportOptions(context, controller, () {}),
                  child: const Text('Open Import'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Import'));
        await tester.pumpAndSettle();

        expect(
          find.text('Kuveyt Türk Katılım Bankası · EXCEL (.xlsx)'),
          findsOneWidget,
        );
        expect(find.text('Cihazdan Dosya Seç (.xlsx)'), findsOneWidget);
        expect(find.byKey(const Key('btn_import_change_bank')), findsOneWidget);
        expect(find.text('Değiştir'), findsOneWidget);
        expect(
          find.byKey(const Key('btn_import_paste_statement')),
          findsOneWidget,
        );
        expect(
          find.text('Ekstre Metni Yapıştır / Detaylı Eşleştir'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'import sheet reflects CSV bank account and opens statement page for pasting',
      (tester) async {
        controller.configureBankAccount(
          bankCode: 'IS_BANKASI',
          iban: 'TR560006400000112345678901',
          accountHolder: 'Begonya Sitesi Yönetimi',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () =>
                      showStatementImportOptions(context, controller, () {}),
                  child: const Text('Open Import'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Import'));
        await tester.pumpAndSettle();

        expect(find.text('Türkiye İş Bankası · CSV (.csv)'), findsOneWidget);
        expect(find.text('Cihazdan Dosya Seç (.csv)'), findsOneWidget);

        await tester.tap(find.byKey(const Key('btn_import_paste_statement')));
        await tester.pumpAndSettle();

        expect(find.byType(BankStatementReconciliationPage), findsOneWidget);
      },
    );

    testWidgets(
      'expense summary tile says Tahsilata dahil edilmedi and shows amount',
      (tester) async {
        final expenseItem = ReconciliationQueueItem(
          matchId: 'exp-1',
          transaction: BankStatementParsedItem(
            transactionId: 'TXN-EXP-1',
            date: DateTime(2026, 11, 19),
            amount: Decimal.parse('450.00'),
            currency: 'TRY',
            description: 'Banka komisyonu',
          ),
          confidenceScore: 0,
          amountMatchesBalance: false,
          status: 'GIDER',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ImportSummaryReviewDialog(
                queue: [expenseItem],
                fileName: 'ekstre.xlsx',
                onConfirm: (_, _) async => true,
                onShowUnmatched: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Gider / Masraf (1)'), findsOneWidget);
        expect(find.text('Tahsilata dahil edilmedi'), findsOneWidget);
        expect(find.text(formatTry(Decimal.parse('450.00'))), findsOneWidget);
        expect(find.text('Aidattan Düşüldü'), findsNothing);
      },
    );

    testWidgets(
      'leaving BankStatementReconciliationPage clears stale format rejection banner',
      (tester) async {
        final rejected = controller.parseBankStatementFile(
          fileName: 'yanlis.csv',
          bytes: Uint8List.fromList('tarih;tutar\n01.01.2026;100'.codeUnits),
        );
        expect(rejected, isFalse);
        expect(controller.bankStatementError, contains('Format Reddedildi'));
        expect(controller.bankStatementError, contains('İpucu:'));

        final navigatorKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navigatorKey,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => BankStatementReconciliationPage.open(
                    context,
                    controller: controller,
                  ),
                  child: const Text('Go To Statement'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Go To Statement'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Format Reddedildi'), findsOneWidget);

        navigatorKey.currentState!.pop();
        await tester.pumpAndSettle();

        expect(controller.bankStatementError, isNull);
      },
    );

    test(
      'fetchBankAccount clears bankStatementError when server returns a different bank',
      () async {
        final initial = SiteBankAccount(
          id: '1',
          siteId: 's1',
          bankCode: 'KUVEYT_TURK',
          bankName: 'Kuveyt Türk Katılım Bankası',
          iban: 'TR200020500009863791600001',
          accountHolder: 'Begonya Sitesi',
          statementFormat: 'EXCEL',
          updatedAt: DateTime(2026, 1, 1),
        );
        final updated = initial.copyWith(
          bankCode: 'AKBANK',
          bankName: 'Akbank',
          iban: 'TR960004600009863791600001',
          statementFormat: 'CSV',
        );
        final repo = _FakeBankAccountRepo(initial);
        final liveController = DashboardController(
          startAuthenticated: true,
          isTestMode: false,
          reconciliationRepository: repo,
        );
        await liveController.fetchBankAccount('s1');
        expect(liveController.siteBankAccount?.bankCode, 'KUVEYT_TURK');

        final rejected = liveController.parseBankStatementFile(
          fileName: 'ekstre.csv',
          bytes: Uint8List.fromList('a;b'.codeUnits),
        );
        expect(rejected, isFalse);
        expect(liveController.bankStatementError, isNotNull);

        repo.accountToReturn = updated;
        await liveController.fetchBankAccount('s1');

        expect(liveController.siteBankAccount?.bankCode, 'AKBANK');
        expect(liveController.bankStatementError, isNull);
      },
    );
  });
}
