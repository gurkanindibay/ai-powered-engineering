// What a resident sees they owe and what became of their card payment (#1998).
@Tags(['finance'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/l10n/joint_liability_strings.dart';
import 'package:sitepulse/ui/components/hero_balance_card.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(json.encode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, Object?> _item(String amount) => {
  'due_id': '9',
  'period': 'Ekim 2026',
  'expense_type': 'OPERATIONAL_DUES',
  'due_date': '2026-10-15',
  'days_overdue': 24,
  'principal_outstanding': amount,
  'penalty_outstanding': '0.00',
  'total_outstanding': amount,
  'limitation_warning': false,
};

Map<String, Object?> _statement({
  List<Object?> own = const [],
  List<Object?> joint = const [],
  String total = '0.00',
}) => {
  'unit_id': '14',
  'unit_label': 'A Blok D:14',
  'as_of': '2026-11-08',
  'debtors': [
    {
      'debtor_type': 'OWNER',
      'name': 'Ahmet Yılmaz',
      'principal_outstanding': total,
      'penalty_outstanding': '0.00',
      'total_outstanding': total,
      'advance_balance': '0.00',
      'open_items': own,
      'jointly_liable_open_items': joint,
    },
  ],
  'receipts': <Object?>[],
};

Map<String, Object?> _intent(String status, {String? receipt, String? why}) => {
  'id': 'i1',
  'amount': '150.00',
  'status': status,
  'checkout_url': 'https://payments.example.test/checkout/i1',
  'receipt_number': receipt,
  'failure_reason': why,
};

Future<void> _pumpStatement(WidgetTester tester) async {
  tester.view.physicalSize = const Size(375, 812);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: const ResidentStatementPage(
        unitId: '14',
        subtitle: 'A Blok D:14',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Serves a statement with one debt until [outcome] reports it captured.
void _serveCheckout(Map<String, Object?> Function() outcome) {
  ApiClient.transport = MockClient((request) async {
    final path = request.url.path;
    if (path.contains('/payment-intents')) {
      return request.method == 'POST'
          ? _json(_intent('CREATED'), 201)
          : _json(outcome());
    }
    if (path.endsWith('/statement')) {
      return _json(
        outcome()['status'] == 'CAPTURED'
            ? _statement()
            : _statement(own: [_item('150.00')], total: '150.00'),
      );
    }
    return _json(<Object?>[]);
  });
}

Future<void> _payTheDebt(WidgetTester tester) async {
  final debt = find.byKey(const Key('designate_9'));
  await tester.ensureVisible(debt);
  await tester.tap(debt);
  await tester.pump();
  final pay = find.byKey(const Key('designate_pay'));
  await tester.ensureVisible(pay);
  await tester.tap(pay);
  await tester.pumpAndSettle();
}

MyUnit _flat(int no, String owed, {String? due, String? joint}) => MyUnit(
  unitId: 'u-$no',
  block: 'A Blok',
  unitNo: no,
  outstanding: Decimal.parse(owed),
  jointlyLiable: joint == null ? null : Decimal.parse(joint),
  oldestDueDate: due == null ? null : DateTime.parse(due),
);

Future<void> _pumpHero(
  WidgetTester tester, {
  required String joint,
  List<MyUnit> flats = const [],
}) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: SingleChildScrollView(
        child: HeroBalanceCard(
          dues: DuesLiability(
            id: '',
            unitId: 'u-2',
            period: '',
            principalAmount: Decimal.zero,
            delayPenalty: Decimal.zero,
            totalAmount: Decimal.zero,
            dueDate: DateTime(2026, 11, 30),
            status: DebtStatus.paid,
          ),
          siteName: 'Site',
          unitName: 'A Blok D:2',
          unitId: 'u-2',
          isOffline: false,
          jointlyLiableTotal: Decimal.parse(joint),
          myUnits: flats,
          onSwitchUnit: (_) {},
          onPayPressed: () {},
          onDetailPressed: () {},
        ),
      ),
    ),
  ),
);

void main() {
  late http.Client previous;
  setUp(() => previous = ApiClient.transport);
  tearDown(() {
    ApiClient.transport = previous;
    ApiClient.clearSession();
  });

  // covers: SC-11-05-25
  testWidgets('a card payment from the statement waits, then shows its receipt', (
    tester,
  ) async {
    var outcome = _intent('CREATED');
    _serveCheckout(() => outcome);
    await _pumpStatement(tester);
    await _payTheDebt(tester);

    expect(
      find.textContaining('Ödeme sayfası yeni sekmede açıldı'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('designate_9')), findsOneWidget);

    outcome = _intent('CAPTURED', receipt: 'TAH-2026-000001');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.textContaining('TAH-2026-000001'), findsOneWidget);
    expect(
      find.textContaining('Ödeme sayfası yeni sekmede açıldı'),
      findsNothing,
    );
    expect(find.byKey(const Key('designate_9')), findsNothing);
    expect(find.text('Borcunuz yok'), findsOneWidget);
  });

  // covers: SC-11-05-25
  testWidgets('a refused card payment keeps the debt and says why', (
    tester,
  ) async {
    var outcome = _intent('CREATED');
    _serveCheckout(() => outcome);
    await _pumpStatement(tester);
    await _payTheDebt(tester);

    outcome = _intent('FAILED', why: 'Kart limiti yetersiz');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.textContaining('Kart limiti yetersiz'), findsOneWidget);
    expect(find.byKey(const Key('designate_9')), findsOneWidget);
  });

  // covers: SC-13-10-14
  testWidgets('the statement does not call a jointly liable owner debt-free', (
    tester,
  ) async {
    ApiClient.transport = MockClient(
      (request) async => request.url.path.endsWith('/statement')
          ? _json(_statement(joint: [_item('3407.50')]))
          : _json(<Object?>[]),
    );
    await _pumpStatement(tester);

    expect(find.text('Borcunuz yok'), findsNothing);
    expect(
      find.text(JointLiabilityStrings.onlyDebt('₺3.407,50')),
      findsOneWidget,
    );
    expect(find.text(JointLiabilityStrings.excludedFromTotal), findsOneWidget);
  });

  // covers: SC-13-10-14
  testWidgets('the home card names joint debt beside the total of all flats', (
    tester,
  ) async {
    await _pumpHero(
      tester,
      joint: '3407.50',
      flats: [
        _flat(2, '0', joint: '3407.50'),
        _flat(4, '1665.00', due: '2026-10-15'),
        _flat(6, '0', joint: '100.00'),
      ],
    );

    expect(
      find.text('Tüm dairelerinizin açık borcu: ₺1.665,00'),
      findsOneWidget,
    );
    expect(
      find.text(JointLiabilityStrings.allFlats('₺3.507,50')),
      findsOneWidget,
    );
    expect(find.textContaining('D:6: ₺100,00 müşterek borç'), findsOneWidget);
    expect(find.text(JointLiabilityStrings.onlyBadge), findsOneWidget);
    expect(find.text('Bu dairede aktif aidat borcu yok'), findsNothing);
  });

  group('opening flat', () {
    Map<String, Object?> dashboard(String title, List<Object?> dues) => {
      'site_title': 'Site • A Blok $title',
      'dues': dues,
      'my_units': [
        {
          'unit_id': 'u-2',
          'block': 'A Blok',
          'unit_number': 2,
          'outstanding': '0.00',
        },
        {
          'unit_id': 'u-4',
          'block': 'A Blok',
          'unit_number': 4,
          'outstanding': '1522.50',
          'oldest_due_date': '2026-10-15',
        },
      ],
    };
    const debt = {
      'id': '16',
      'period': 'Ekim 2026',
      'principal_amount': '1500.00',
      'delay_penalty': '22.50',
      'total_amount': '1522.50',
      'due_date': '2026-10-15',
      'days_overdue': 9,
      'status': 'OVERDUE',
    };

    Future<DashboardController> signIn({bool secondFlatFails = false}) async {
      ApiClient.transport = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/u-2/dashboard')) {
          return _json(dashboard('D:2', const []));
        }
        if (path.endsWith('/u-4/dashboard')) {
          return secondFlatFails
              ? _json({'message': 'down'}, 500)
              : _json(dashboard('D:4', const [debt]));
        }
        return _json(<Object?>[]);
      });
      final controller = DashboardController(isTestMode: true);
      controller.setActiveUnitForTesting(
        ApartmentUnit.empty.copyWith(id: 'u-2'),
      );
      await controller.fetchResidentDashboard('u-2');
      return controller;
    }

    // covers: SC-13-10-15
    test('is the one with the oldest open debt', () async {
      final controller = await signIn();
      expect(controller.activeUnit.id, 'u-4');
      expect(controller.primaryDues.totalAmount, Decimal.parse('1522.50'));

      // The resident's own choice afterwards stands.
      await controller.switchUnit(controller.myUnits.first);
      expect(controller.activeUnit.id, 'u-2');
      await controller.fetchResidentDashboard('u-2');
      expect(controller.activeUnit.id, 'u-2');
    });

    // covers: SC-13-10-15
    test('stays the first one when the other cannot be loaded', () async {
      final controller = await signIn(secondFlatFails: true);
      expect(controller.activeUnit.id, 'u-2');
      expect(controller.residentDashboardLoad.isAnswered('u-2'), isTrue);
      expect(controller.myUnits, hasLength(2));
    });
  });

  // covers: SC-06-03-04
  test('a password account is told to sign in with its password', () {
    expect(
      AppStrings.localizedErrorMessage(
        'CONFLICT',
        fallback:
            'Sign in with your existing method before linking a Google identity',
      ),
      AppStrings.googleSignInPasswordAccount,
    );
  });

  // covers: SC-06-03-03
  test('an unknown Google account is told it needs an invitation link', () {
    for (final refusal in [
      'An invitation token is required',
      'No account exists for this Google identity. Ask your site manager for an invitation link.',
    ]) {
      expect(
        AppStrings.localizedErrorMessage('VALIDATION_FAILED', fallback: refusal),
        AppStrings.googleAccountNotRegistered,
        reason: refusal,
      );
    }
  });
}
