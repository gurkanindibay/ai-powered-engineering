@Tags(['finance'])
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/reconciliation/views/bank_statement_reconciliation_page.dart';
import 'package:sitepulse/ui/features/reconciliation/widgets/reconciliation_account_section.dart';
import 'package:sitepulse/ui/features/reconciliation/view_models/reconciliation_controller.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';

import 'test_fixtures.dart';

class _Repo implements ReconciliationRepository {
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

  _Repo(this.outcomes);
  final List<Object?> outcomes; // an exception to throw, or null to succeed
  int saves = 0;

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
  }) async {
    final outcome = outcomes[saves++];
    if (outcome != null) throw outcome;
    return TestFixtures.siteBankAccount;
  }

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
  }) async => items;
}

const _stepUp = ApiException(
  message: 'Password check required.',
  statusCode: 403,
  code: 'STEP_UP_REQUIRED',
);

ReconciliationController _controller(_Repo repo) => ReconciliationController(
      repository: repo,
      isTestModeProvider: () => false,
      siteIdProvider: () => 'site-1',
      activeUnitSiteIdProvider: () => 'site-1',
      userIdProvider: () => 'usr-1',
      requestIsCurrent: (_) => true,
    );

void _save(ReconciliationController c) => c.configureBankAccount(
      bankCode: 'KUVEYT_TURK',
      iban: 'TR620020500009863791600001',
      accountHolder: 'Begonya Sitesi Yönetimi',
    );

void main() {
  test('a refused bank account save asks for the password and succeeds on retry', () async {
    final repo = _Repo([_stepUp, null]);
    final controller = _controller(repo);
    _save(controller);
    await controller.bankAccountSync;
    expect(controller.bankAccountNeedsStepUp, isTrue);
    expect(controller.bankStatementError, isNull);

    await controller.retryBankAccountSync();
    expect(repo.saves, 2);
    expect(controller.bankAccountNeedsStepUp, isFalse);
    expect(controller.bankStatementError, isNull);
  });

  test('a declined password check restores the previous account and reports it', () async {
    final controller = _controller(_Repo([_stepUp]));
    final before = controller.siteBankAccount;
    _save(controller);
    await controller.bankAccountSync;
    controller.revertBankAccount('Şifre doğrulanmadı.');
    expect(controller.siteBankAccount, before);
    expect(controller.bankStatementError, 'Şifre doğrulanmadı.');
    expect(controller.bankAccountNeedsStepUp, isFalse);
  });

  test('any other save failure is reported instead of kept silently', () async {
    final controller = _controller(_Repo([const ApiException(message: 'x', statusCode: 500)]));
    _save(controller);
    await controller.bankAccountSync;
    expect(controller.bankAccountNeedsStepUp, isFalse);
    expect(controller.siteBankAccount, isNull);
    expect(controller.bankStatementError, isNotNull);
  });

  testWidgets('declining the password prompt keeps the dialog open with an error', (tester) async {
    final controller = DashboardController(
      startAuthenticated: true,
      reconciliationRepository: _Repo([_stepUp]),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: ReconciliationAccountSection(controller: controller))),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reconciliation_add_bank_account_btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'TR190020500009863791600001');
    await tester.enterText(find.byType(TextFormField).last, 'Begonya Sitesi Yönetimi');
    await tester.tap(find.text('Kaydet & Formatı Uygula'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('step_up_password')), findsOneWidget);
    Navigator.of(tester.element(find.byKey(const Key('step_up_password')))).pop();
    await tester.pumpAndSettle();

    expect(find.text('Şifre doğrulanmadı. Banka hesabı değiştirilmedi.'), findsOneWidget);
    expect(find.textContaining('olarak güncellendi'), findsNothing);
    expect(controller.siteBankAccount, isNull);
  });

  // covers: SC-07-06-09
  test('a server IBAN refusal is shown in Turkish, without advising a retry (#1828)', () async {
    final controller = _controller(_Repo([
      const ApiException(
        message: 'Reworded server text.',
        statusCode: 400,
        code: 'IBAN_CHECK_DIGITS',
      ),
    ]));
    _save(controller);
    await controller.bankAccountSync;
    expect(controller.bankStatementError, contains('kontrol basamağı'));
    expect(controller.bankStatementError, isNot(contains('tekrar deneyin')));
  });

  // covers: SC-07-06-10
  testWidgets('a mistyped IBAN is named at the field, before the password step (#1828)', (tester) async {
    final repo = _Repo([_stepUp]);
    final controller = DashboardController(
      startAuthenticated: true,
      reconciliationRepository: repo,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: ReconciliationAccountSection(controller: controller))),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reconciliation_add_bank_account_btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'TR200020500009863791600001');
    await tester.enterText(find.byType(TextFormField).last, 'Begonya Sitesi Yönetimi');
    await tester.tap(find.text('Kaydet & Formatı Uygula'));
    await tester.pumpAndSettle();

    expect(find.text('IBAN kontrol basamağı geçerli değil.'), findsWidgets);
    expect(find.byKey(const Key('step_up_password')), findsNothing);
    expect(repo.saves, 0);
  });

  // covers: SC-07-06-11
  testWidgets('the statement page shows the new bank as soon as it is saved (#1827)', (tester) async {
    final controller = DashboardController(startAuthenticated: true, isTestMode: true);
    controller.parseBankStatementFile(fileName: 'eski.pdf', bytes: Uint8List(0));
    await tester.pumpWidget(MaterialApp(
      home: BankStatementReconciliationPage(controller: controller),
    ));
    await tester.pumpAndSettle();

    controller.configureBankAccount(
      bankCode: 'AKBANK',
      iban: 'TR960004600009863791600001',
      accountHolder: 'Begonya Sitesi Yönetimi',
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Akbank'), findsWidgets);
    expect(find.textContaining('Format Reddedildi'), findsNothing);
  });

  testWidgets('editing IBAN or changing bank clears the bank-code error banner', (
    tester,
  ) async {
    final controller = DashboardController(
      startAuthenticated: true,
      reconciliationRepository: _Repo([]),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReconciliationAccountSection(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('reconciliation_add_bank_account_btn')),
    );
    await tester.pumpAndSettle();

    // Valid Akbank IBAN while Kuveyt Türk is selected triggers bank-code error.
    await tester.enterText(
      find.byType(TextFormField).first,
      'TR960004600009863791600001',
    );
    await tester.enterText(
      find.byType(TextFormField).last,
      'Begonya Sitesi Yönetimi',
    );
    await tester.ensureVisible(find.text('Kaydet & Formatı Uygula'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaydet & Formatı Uygula'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.textContaining('hesabına ait değil'), findsWidgets);

    // Editing the IBAN immediately clears the stale dialog error banner.
    await tester.enterText(
      find.byType(TextFormField).first,
      'TR620020500009863791600001',
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.error_outline), findsNothing);
    expect(find.textContaining('hesabına ait değil'), findsNothing);
  });
}
