import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse/ui/features/opening_balances/views/opening_balances_page.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse/ui/features/opening_balances/widgets/opening_setup_tile.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';
import 'package:sitepulse_domain/domain/repositories/opening_balance_repository.dart';
import 'package:sitepulse_domain/domain/services/opening_csv_parser.dart';

const _units = [
  OpeningUnit(unitId: '1', block: 'A Blok', unitNumber: 1, hasTenant: true),
  OpeningUnit(unitId: '2', block: 'A Blok', unitNumber: 2),
];

final _today = DateTime(2026, 5, 12);

class _FakeRepository implements OpeningBalanceRepository {
  _FakeRepository({this.draft, this.confirmed = false});

  OpeningDraft? draft;
  bool confirmed;

  /// The server's answer to the next corrections, when it refuses them.
  String? refusal;
  final saved = <OpeningDraft>[];
  int confirmations = 0;
  final corrections = <OpeningCorrectionRequest>[];

  OpeningBalances get _view => OpeningBalances(
    draft: draft,
    confirmed: confirmed,
    fiscalYearStartMonth: 1,
    units: _units,
    corrections: [
      for (final request in corrections)
        OpeningCorrection(
          target: request.target,
          unitId: request.unitId,
          oldAmount: _d('900'),
          oldLateFee: _d('90'),
          newAmount: request.amount,
          newLateFee: request.lateFee,
          effectiveDate: _today,
          reason: request.reason,
          createdBy: 'Ayşe Yılmaz',
        ),
    ],
  );

  @override
  Future<OpeningBalances> correct(OpeningCorrectionRequest request) async {
    if (refusal != null) {
      throw ApiException(
        message: refusal!,
        statusCode: 400,
        code: 'VALIDATION_FAILED',
      );
    }
    corrections.add(request);
    return _view;
  }

  @override
  Future<OpeningBalances> load() async => _view;

  @override
  Future<OpeningBalances> saveDraft(OpeningDraft next) async {
    saved.add(next);
    draft = next;
    return _view;
  }

  @override
  Future<OpeningBalances> confirm() async {
    confirmations++;
    confirmed = true;
    return _view;
  }
}

Decimal _d(String value) => Decimal.parse(value);

class _Statements implements PaymentsPhase2Repository {
  @override
  Future<ResidentStatement> statement(String unitId) async =>
      ResidentStatement.fromJson({
        'unit_id': unitId,
        'unit_label': 'A Blok D:1',
        'as_of': '2026-05-12',
        'debtors': [
          {
            'debtor_type': 'OWNER',
            'open_items': [
              {
                'due_id': '7',
                'period': 'Şubat 2026',
                'expense_type': 'OPERATIONAL_DUES',
                'due_date': '2026-02-10',
                'principal_outstanding': '900.00',
                'total_outstanding': '900.00',
                'opening_balance': true,
              },
            ],
          },
        ],
      });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OpeningDraft _draft() => OpeningDraft(
  openingDate: DateTime(2026, 5, 1),
  cash: _d('1500'),
  bank: _d('42000'),
  reserve: _d('2000'),
  vendorPayables: _d('750'),
  lines: [
    OpeningLine(
      unitId: '1',
      debtor: OpeningDebtor.owner,
      kind: OpeningLineKind.debt,
      periodKey: '2026-02',
      dueDate: DateTime(2026, 2, 10),
      principal: _d('900'),
      lateFee: _d('90'),
    ),
  ],
);

Future<void> _tap(WidgetTester tester, String key) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String key, String text) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.enterText(target, text);
  await tester.pump();
}

Future<void> _pump(
  WidgetTester tester,
  _FakeRepository repository, {
  bool canManage = true,
  double width = 375,
}) async {
  tester.view.physicalSize = Size(width, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: OpeningBalancesPage(
        repository: repository,
        canManage: canManage,
        today: _today,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('OB-2 the first year runs to the day before the next year start', () {
    final short = firstFiscalYear(DateTime(2026, 5, 1), 1);
    expect((short.year, short.end), (2026, DateTime(2026, 12, 31)));
    final full = firstFiscalYear(DateTime(2026, 7, 1), 7);
    expect((full.year, full.end), (2027, DateTime(2027, 6, 30)));
  });

  test('OB-1 the dates on offer are month starts up to next month', () {
    final options = openingDateOptions(_today);
    expect(options.first, DateTime(2026, 6, 1));
    expect(options.every((date) => date.day == 1), isTrue);
  });

  test('Q6 the CSV reads debts and credits and names each wrong row', () {
    final rows = parseOpeningCsv(
      '${openingCsvTemplate()}'
      'A Blok;9;Malik;Borç;2026-02;10.02.2026;1;;\n'
      'A Blok;2;Kiracı;Borç;2026-02;10.02.2026;1;;\n'
      'A Blok;1;Malik;Borç;2026-02;10.05.2026;1;;\n'
      'A Blok;1;Malik;Borç;2026-02;31.02.2026;1;;\n'
      'A Blok;1;Malik;Borç;2026-02;10.02.2026;1,234;;\n',
      units: _units,
      openingDate: DateTime(2026, 5, 1),
    );
    expect(rows.take(2).map((row) => row.line?.total), [_d('990'), _d('600')]);
    expect(rows.skip(2).map((row) => row.error), [
      'Daire bulunamadı.',
      'Bu dairede kiracı kaydı yok.',
      'Vade açılış tarihinden önce olmalıdır.',
      'Vade GG.AA.YYYY biçiminde olmalıdır.',
      'Geçerli bir tutar girin.',
    ]);
  });

  test('Q6 the CSV refuses a debt and a credit for one debtor of a flat', () {
    final rows = parseOpeningCsv(
      '${openingCsvColumns.join(';')}\n'
      'A Blok;1;Malik;Borç;2026-02;10.02.2026;900;;\n'
      'A Blok;1;Malik;Alacak;;;5;;\n'
      'A Blok;1;Kiracı;Alacak;;;5;;\n'
      'A Blok;2;Malik;Alacak;;;5;;\n',
      units: _units,
      openingDate: DateTime(2026, 5, 1),
    );
    expect(rows.map((row) => row.error), [
      null,
      'Aynı borçlu için hem borç hem alacak girilemez.',
      null,
      null,
    ]);
  });

  // covers: SC-07-28-14
  testWidgets('OB-7 a carried-over debt is labelled Devir borcu', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ResidentStatementPage(
          unitId: '1',
          subtitle: 'A Blok D:1',
          repository: _Statements(),
          staffView: true,
          readOnlyRole: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Devir borcu · vade 10.02.2026'),
      findsOneWidget,
    );
  });

  for (final width in [320.0, 375.0]) {
    // covers: SC-07-28-11
    testWidgets('OB-10 a manager enters, reviews and confirms at $width', (
      tester,
    ) async {
      final repository = _FakeRepository();
      await _pump(tester, repository, width: width);

      await _tap(tester, 'opening_date');
      await _tap(tester, 'opening_date_option_2026-05-01');
      expect(find.textContaining('31 Aralık 2026'), findsOneWidget);
      await _tap(tester, 'opening_next');

      await _enter(tester, 'opening_cash', '1.500,00');
      await _enter(tester, 'opening_reserve', '2.000,00');
      await _tap(tester, 'opening_next');
      // Reserve above cash and bank stops the step.
      expect(find.byKey(const Key('opening_cash')), findsOneWidget);
      await _enter(tester, 'opening_bank', '42.000,00');
      await _tap(tester, 'opening_next');

      await _tap(tester, 'opening_unit_1');
      await _tap(tester, 'opening_month');
      await _tap(tester, 'opening_month_option_2026-02');
      await _enter(tester, 'opening_principal', '900,00');
      await _enter(tester, 'opening_late_fee', '90,00');
      await _tap(tester, 'opening_flat_done');
      expect(find.textContaining('990,00'), findsOneWidget);
      await _tap(tester, 'opening_next');

      expect(tester.takeException(), isNull);
      final saved = repository.saved.last;
      expect(saved.cash, _d('1500'));
      expect(saved.totalDebts, _d('990'));
      expect(saved.lines.single.dueDate, DateTime(2026, 2, 10));

      await _tap(tester, 'opening_confirm');
      await _tap(tester, 'opening_confirm_accept');
      expect(repository.confirmations, 1);
      expect(find.byKey(const Key('opening_status')), findsOneWidget);
      expect(find.byKey(const Key('opening_confirm')), findsNothing);
      // #2147: a flat's credit is named apart from a flat's debt.
      expect(find.text('Daire alacakları (avans)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  // covers: SC-07-28-12
  testWidgets('Q6 a CSV is previewed and taken only without errors', (
    tester,
  ) async {
    final repository = _FakeRepository(draft: _draft());
    await _pump(tester, repository);
    await _tap(tester, 'opening_next');
    await _tap(tester, 'opening_next');
    await _tap(tester, 'opening_csv');

    await _enter(
      tester,
      'opening_csv_text',
      '${openingCsvColumns.join(';')}\nA Blok;9;Malik;Alacak;;;5;;',
    );
    expect(find.textContaining('1 satır hatalı'), findsOneWidget);
    final apply = find.byKey(const Key('opening_csv_apply'));
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);

    await _enter(
      tester,
      'opening_csv_text',
      '${openingCsvColumns.join(';')}\nA Blok;2;Malik;Alacak;;;600,00;;',
    );
    await _tap(tester, 'opening_csv_apply');
    expect(find.textContaining('600,00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final confirmed in [true, false]) {
    // covers: SC-07-28-15
    testWidgets('the auditor and accountant only read (confirmed=$confirmed)', (
      tester,
    ) async {
      await _pump(
        tester,
        _FakeRepository(draft: _draft(), confirmed: confirmed),
        canManage: false,
        width: 320,
      );
      expect(find.byKey(const Key('opening_status')), findsOneWidget);
      expect(find.textContaining('Devir borcu'), findsOneWidget);
      expect(find.byKey(const Key('opening_next')), findsNothing);
      expect(find.byKey(const Key('opening_save_draft')), findsNothing);
      expect(find.byKey(const Key('opening_add_correction')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  // covers: SC-07-28-17
  testWidgets('a debt the new opening date does not allow is named', (
    tester,
  ) async {
    final repository = _FakeRepository(draft: _draft());
    await _pump(tester, repository, width: 320);
    const hint = Key('opening_late_debts');
    expect(find.byKey(hint), findsNothing);

    await _tap(tester, 'opening_date');
    await _tap(tester, 'opening_date_option_2026-02-01');
    expect(find.byKey(hint), findsOneWidget);
    expect(find.textContaining('A Blok'), findsWidgets);

    await _tap(tester, 'opening_next');
    await _tap(tester, 'opening_next');
    expect(find.byKey(hint), findsOneWidget);
    await _tap(tester, 'opening_next');
    expect(repository.saved, isEmpty);
    expect(find.byKey(const Key('opening_csv')), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Lets the warning toast finish.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  for (final width in [320.0, 375.0]) {
    // covers: SC-07-28-18
    testWidgets('OB-12 a manager corrects a confirmed debt at $width', (
      tester,
    ) async {
      final repository = _FakeRepository(draft: _draft(), confirmed: true);
      await _pump(tester, repository, width: width);

      await _tap(tester, 'opening_add_correction');
      await _tap(tester, 'opening_correction_target');
      await _tap(tester, 'opening_target_line_0');
      await _enter(tester, 'opening_correction_amount', '700,00');
      // A correction needs a reason.
      await _tap(tester, 'opening_correction_save');
      expect(repository.corrections, isEmpty);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      await _enter(tester, 'opening_correction_reason', 'Defter yanlış okundu');
      await _tap(tester, 'opening_correction_save');
      expect(find.textContaining('₺990,00 → ₺790,00'), findsOneWidget);
      await _tap(tester, 'opening_correction_accept');
      expect(find.textContaining('Ayşe Yılmaz'), findsOneWidget);

      final request = repository.corrections.single;
      expect(request.target, OpeningTarget.debt);
      expect((request.amount, request.lateFee), (_d('700'), _d('90')));
      expect(find.byKey(const Key('opening_correction_0')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('OB-12 a missed debt keeps the month chosen for it', (
    tester,
  ) async {
    final repository = _FakeRepository(draft: _draft(), confirmed: true);
    await _pump(tester, repository);

    await _tap(tester, 'opening_add_correction');
    await _tap(tester, 'opening_correction_target');
    await _tap(tester, 'opening_target_new_debt');
    await _tap(tester, 'opening_correction_flat');
    await _tap(tester, 'opening_correction_unit_2');
    await _tap(tester, 'opening_correction_month');
    await _tap(tester, 'opening_correction_month_2026-03');
    await _tap(tester, 'opening_correction_due');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await _enter(tester, 'opening_correction_amount', '100,00');
    await _enter(tester, 'opening_correction_reason', 'Unutulan borç');
    await _tap(tester, 'opening_correction_save');
    await _tap(tester, 'opening_correction_accept');

    final request = repository.corrections.single;
    // The picker offers the day before the opening date, a month after.
    expect(request.periodKey, '2026-03');
    expect(request.dueDate, DateTime(2026, 4, 30));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  const refusals = {
    'A flat and debtor cannot have both a debt and a credit':
        'Aynı daire ve borçlu için hem devir borcu hem de alacak olamaz.',
    'The debt was already removed; to bring it back, add it as a missed debt': 'Bu borç daha önce kaldırılmış. Geri getirmek için unutulan devir borcu olarak ekleyin.',
    'Save the opening balances first': 'Önce açılış bakiyelerini kaydedin.',
    'A debt line needs its original month, due date and liable person':
        'Borç satırı için ay, vade tarihi ve sorumlu kişi gerekir.',
    'Confirm the opening balances first': 'Önce açılış bakiyelerini onaylayın.',
    'The correction changes nothing': 'Düzeltme hiçbir şeyi değiştirmiyor.',
    'The reason needs 5 to 500 characters':
        'Gerekçe 5 ile 500 karakter arasında olmalıdır.',
    'A debt needs its original month and due date':
        'Borcun ayını ve vade tarihini seçin.',
    'Amounts must be zero or more with at most two decimals':
        'Tutarlar sıfır veya daha büyük, en çok iki ondalıklı olmalıdır.',
    'The reserve fund cannot exceed the cash and bank money':
        'Yedek akçe, kasa ve banka toplamını aşamaz.',
    'A debt line needs a principal or a late fee, and a credit line an amount':
        'Borç için anapara veya gecikme tazminatı, alacak için tutar girin.',
    'The original due date must be before the opening date':
        'Vade tarihi açılış tarihinden önce olmalıdır.',
    'The original month must be before the opening date':
        'Borcun ayı açılış tarihinden önce olmalıdır.',
    'A debt cannot be reduced below what has already been paid on it':
        'Borç, ödenmiş tutarın altına düşürülemez.',
    'The credit cannot be reduced below what has already been used':
        'Alacak, kullanılmış tutarın altına düşürülemez.',
  };

  testWidgets('OB-12 the correction screen shows why it was refused', (
    tester,
  ) async {
    final repository = _FakeRepository(draft: _draft(), confirmed: true)
      ..refusal = 'The correction changes nothing';
    await _pump(tester, repository);

    await _tap(tester, 'opening_add_correction');
    await _tap(tester, 'opening_correction_target');
    await _tap(tester, 'opening_target_CASH');
    await _enter(tester, 'opening_correction_amount', '100,00');
    await _enter(tester, 'opening_correction_reason', 'Sayım farkı');
    await _tap(tester, 'opening_correction_save');
    await _tap(tester, 'opening_correction_accept');

    expect(find.text('Düzeltme hiçbir şeyi değiştirmiyor.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('OB-12 reserve above cash and bank stops inline on correction', (
    tester,
  ) async {
    final repository = _FakeRepository(draft: _draft(), confirmed: true);
    await _pump(tester, repository);

    await _tap(tester, 'opening_add_correction');
    await _tap(tester, 'opening_correction_target');
    await _tap(tester, 'opening_target_RESERVE');
    await _enter(tester, 'opening_correction_amount', '999.999,00');
    await _enter(tester, 'opening_correction_reason', 'Hatalı yedek girişi');
    await _tap(tester, 'opening_correction_save');

    expect(find.text('Yedek akçe kasa ve banka toplamını aşamaz'), findsOneWidget);
    expect(find.byKey(const Key('opening_correction_accept')), findsNothing);
    expect(repository.corrections, isEmpty);
  });

  // covers: SC-07-28-19
  test('OB-12 every opening balance refusal tells the manager why', () {
    for (final MapEntry(key: server, value: shown) in refusals.entries) {
      expect(AppStrings.localizeBackendMessage(server), shown, reason: server);
    }
  });

  // covers: SC-07-28-30
  testWidgets('closing the setup step reports that debts may have changed', (
    tester,
  ) async {
    var closed = 0;
    registerDataRepositories();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OpeningSetupTile(
            repository: _FakeRepository(),
            onClosed: () => closed++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('setup_step_opening_balances')));
    await tester.pumpAndSettle();
    expect(closed, 0);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(closed, 1);
  });

  // covers: SC-07-28-16
  testWidgets('§4 the setup step is offered until the balances are confirmed', (
    tester,
  ) async {
    Future<void> pump(bool confirmed) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            key: UniqueKey(),
            body: OpeningSetupTile(
              repository: _FakeRepository(confirmed: confirmed),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    const step = Key('setup_step_opening_balances');
    await pump(false);
    expect(find.byKey(step), findsOneWidget);
    await pump(true);
    expect(find.byKey(step), findsNothing);
  });
}
