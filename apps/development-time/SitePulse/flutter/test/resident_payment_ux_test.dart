@Tags(['ui'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/components/payment_checkout_dialog.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dialogs/resident_dues_dialogs.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse_data/data/services/resident_dashboard_cache.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'test_fixtures.dart';

Decimal d(String s) => Decimal.parse(s);

DuesLiability _dues({
  String principal = '1500.00',
  String penalty = '22.50',
  String? total,
  DebtStatus status = DebtStatus.overdue,
  String? paidPenalty,
}) => DuesLiability(
  id: 'due-1',
  unitId: '14',
  period: 'Eylül 2026',
  principalAmount: d(principal),
  delayPenalty: d(penalty),
  paidPenalty: paidPenalty == null ? null : d(paidPenalty),
  totalAmount: total == null ? d(principal) + d(penalty) : d(total),
  dueDate: DateTime(2026, 9, 15),
  daysOverdue: 9,
  status: status,
);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(375, 812);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// The two texts sit on one line with a gap, or on separate lines.
void _expectSeparated(WidgetTester tester, Finder first, Finder second) {
  final a = tester.getRect(first);
  final b = tester.getRect(second);
  expect(
    b.left - a.right >= 8 || b.top >= a.bottom,
    isTrue,
    reason: 'labels run together: $a / $b',
  );
}

Future<void> _pumpCheckout(WidgetTester tester, DuesLiability dues) async {
  _phone(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: PaymentCheckoutDialog(
        dues: dues,
        siteName: 'Begonya Sitesi',
        unitDesc: unitLabel('A Blok', 1),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<DashboardController> _openDetail(
  WidgetTester tester,
  DuesLiability dues,
) async {
  _phone(tester);
  final controller = DashboardController(
    startAuthenticated: true,
    isTestMode: true,
  )..loadTestFixtures();
  controller.setDuesForTesting([dues]);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDuesDetailDialog(context, controller, dues),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  // covers: SC-09-04-23
  testWidgets('captured advance shows the new balance and covered months', (
    tester,
  ) async {
    _phone(tester);
    final previousTransport = ApiClient.transport;
    addTearDown(() {
      ApiClient.transport = previousTransport;
      ApiClient.clearSession();
    });
    ApiClient.transport = MockClient(
      (request) async => http.Response(
        jsonEncode({
          'id': 'intent-advance',
          'amount': '4500.00',
          'status': request.method == 'POST' ? 'CREATED' : 'CAPTURED',
          'provider': 'SANDBOX',
          'receipt_number': 'TAH-2026-000002',
        }),
        request.method == 'POST' ? 201 : 200,
        headers: {'content-type': 'application/json'},
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PaymentCheckoutDialog(
          dues: _dues(total: '0.00'),
          siteName: 'Begonya Sitesi',
          unitDesc: 'A Blok D:1',
          monthlyDue: d('1500.00'),
          nextAccrualMonth: DateTime(2026, 12),
          existingAdvanceBalance: d('1500.00'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.textContaining('3 ay ('));
    await tester.tap(find.textContaining('3 ay ('));
    await tester.ensureVisible(find.textContaining('3D Secure ile'));
    await tester.tap(find.textContaining('3D Secure ile'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.textContaining('Avans bakiyeniz:'), findsOneWidget);
    expect(find.textContaining('6.000,00'), findsOneWidget);
    expect(find.textContaining('Aralık 2026–Mart 2027'), findsOneWidget);
  });

  // covers: SC-09-04-14
  testWidgets('a captured card payment removes the old debt figures', (
    tester,
  ) async {
    final previousTransport = ApiClient.transport;
    addTearDown(() {
      ApiClient.transport = previousTransport;
      ApiClient.clearSession();
    });
    ApiClient.transport = MockClient(
      (request) async => http.Response(
        jsonEncode({
          'id': 'intent-1',
          'amount': '1522.50',
          'status': request.method == 'POST' ? 'CREATED' : 'CAPTURED',
          'provider': 'SANDBOX',
          'receipt_number': request.method == 'POST' ? null : 'TAH-2026-000001',
        }),
        request.method == 'POST' ? 201 : 200,
        headers: {'content-type': 'application/json'},
      ),
    );
    await _pumpCheckout(tester, _dues());
    expect(find.textContaining('Mevcut Borç'), findsOneWidget);

    await tester.ensureVisible(find.textContaining('3D Secure ile'));
    await tester.tap(find.textContaining('3D Secure ile'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.textContaining('TAH-2026-000001'), findsOneWidget);
    expect(find.text('Ödeme Alındı'), findsOneWidget);
    expect(find.text('Ödeme sonrası kalan'), findsOneWidget);
    expect(find.text('Ana sayfaya dön'), findsOneWidget);
    expect(find.textContaining('Mevcut Borç'), findsNothing);
    expect(find.text('Ödenecek Toplam Tutar'), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Ödeme Yöntemini Seçin'), findsNothing);
  });

  testWidgets('the debt label and the current debt never run together', (
    tester,
  ) async {
    await _pumpCheckout(tester, _dues());
    _expectSeparated(
      tester,
      find.text('Ödemek İstediğiniz Tutar'),
      find.textContaining('Mevcut Borç:'),
    );
  });

  // covers: SC-09-03-05
  testWidgets('statement lines keep the label apart from the amount', (
    tester,
  ) async {
    _phone(tester);
    final previous = ApiClient.transport;
    addTearDown(() => ApiClient.transport = previous);
    ApiClient.transport = MockClient(
      (request) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'unit_id': '14',
            'unit_label': 'A Blok D:14',
            'as_of': '2026-11-08',
            'debtors': [
              {
                'debtor_type': 'OWNER',
                'name': 'Ahmet Yılmaz',
                'principal_outstanding': '0.00',
                'penalty_outstanding': '0.00',
                'total_outstanding': '0.00',
                'advance_balance': '0.00',
                'open_items': <Object?>[],
              },
            ],
            'receipts': <Object?>[],
          }),
        ),
        200,
      ),
    );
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

    final label = tester.getRect(find.text('Anapara'));
    // The amount of the same line, not the aging buckets above it.
    final amounts = find
        .text('₺0,00')
        .evaluate()
        .map(
          (e) => tester.getRect(find.byElementPredicate((other) => other == e)),
        );
    final amount = amounts.firstWhere(
      (r) => (r.center.dy - label.center.dy).abs() < 2,
    );
    expect(amount.left - label.right, greaterThanOrEqualTo(8));
  });

  test('a block named "A Blok" is not suffixed with "Blok" again', () {
    expect(unitLabel('A Blok', 1), 'A Blok D:1');
    expect(unitLabel('A', 1), 'A Blok D:1');
    expect(unitLabel('Blok A', 1), 'Blok A D:1');
    expect(blockLabel(' B BLOK '), 'B BLOK');
  });

  // covers: SC-09-03-07
  testWidgets('the amount field uses the Turkish format', (tester) async {
    await _pumpCheckout(tester, _dues());
    final field = find.byType(TextFormField);
    String text() => tester.widget<TextFormField>(field).controller!.text;

    expect(text(), '1.522,50');

    await tester.ensureVisible(find.text('+₺500 Avans'));
    await tester.tap(find.text('+₺500 Avans'));
    await tester.pump();
    expect(text(), '2.022,50');

    // A dot-grouped value without kuruş digits is still refused as sub-kuruş.
    await tester.enterText(field, '1522.505');
    await tester.pump();
    expect(
      find.text('Tutar en fazla 2 kuruş hanesi içerebilir'),
      findsOneWidget,
    );
    expect(
      find.text('Lütfen geçerli bir ödeme tutarı giriniz.'),
      findsOneWidget,
    );
  });

  // covers: SC-09-03-07
  testWidgets('an advance top-up hides the paid month and is retitled', (
    tester,
  ) async {
    await _pumpCheckout(
      tester,
      _dues(total: '0', penalty: '0', status: DebtStatus.paid),
    );
    expect(find.text('Avans Yükleme'), findsOneWidget);
    expect(find.text('Aidat Ödeme Adımı'), findsNothing);
    expect(find.textContaining('Aidat Ana Parası'), findsNothing);
    expect(find.text('Ödenecek Toplam Tutar'), findsNothing);
  });

  testWidgets('advance top-up offers month chips and clear Virtual IBAN copy', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PaymentCheckoutDialog(
          dues: _dues(total: '0', penalty: '0', status: DebtStatus.paid),
          siteName: 'Begonya Sitesi',
          unitDesc: unitLabel('A Blok', 1),
          virtualIban: 'TR410020504213991067000014',
          monthlyDue: d('1500.00'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('1 ay (₺1.500,00)'), findsOneWidget);
    expect(find.textContaining('3 ay (₺4.500,00)'), findsOneWidget);
    expect(find.textContaining('6 ay (₺9.000,00)'), findsOneWidget);
    expect(find.textContaining('(Avans Bakiye)'), findsNothing);
    expect(
      find.textContaining('yaklaşık 1 aylık aidatı karşılar'),
      findsOneWidget,
    );

    await tester.tap(find.text('Sanal IBAN'));
    await tester.pumpAndSettle();
    expect(find.text('Avans Tutarı:'), findsOneWidget);
    expect(find.textContaining('avans bakiyenize eklenir'), findsOneWidget);
    expect(find.textContaining('aidat borcunuzu kapatır'), findsNothing);
  });

  testWidgets('zero-debt statement shows Borcunuz yok and hides aging boxes', (
    tester,
  ) async {
    _phone(tester);
    final previous = ApiClient.transport;
    addTearDown(() => ApiClient.transport = previous);
    ApiClient.transport = MockClient(
      (request) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'unit_id': '14',
            'unit_label': 'A Blok D:14',
            'as_of': '2026-11-08',
            'debtors': [
              {
                'debtor_type': 'OWNER',
                'name': 'Ahmet Yılmaz',
                'principal_outstanding': '0.00',
                'penalty_outstanding': '0.00',
                'total_outstanding': '0.00',
                'advance_balance': '500.00',
                'can_request_virman': true,
                'open_items': <Object?>[],
              },
            ],
            'receipts': <Object?>[],
          }),
        ),
        200,
      ),
    );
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

    expect(find.text('Borcunuz yok'), findsOneWidget);
    expect(find.text('1–30 gün'), findsNothing);
    expect(find.text('90+ gün'), findsNothing);
    // UX11-8: no tenant exists, so transferring to the tenant account is hidden.
    expect(find.textContaining('kiracı hesabına aktar'), findsNothing);
  });

  testWidgets('partial payment preview notes allocation order', (tester) async {
    await _pumpCheckout(tester, _dues());
    await tester.enterText(find.byType(TextFormField), '500,00');
    await tester.pump();
    expect(find.textContaining('önce gecikme ve en eski borç'), findsOneWidget);
  });

  // covers: SC-07-04-03
  testWidgets('partial payment preview closes the oldest month item by item', (
    tester,
  ) async {
    _phone(tester);
    final ekim = _dues(
      principal: '1500.00',
      penalty: '100.00',
      total: '1600.00',
    );
    final kasim = DuesLiability(
      id: 'due-2',
      unitId: '14',
      period: 'Kasım 2026',
      principalAmount: d('1500.00'),
      delayPenalty: d('22.50'),
      totalAmount: d('1522.50'),
      dueDate: DateTime(2026, 11, 15),
      status: DebtStatus.overdue,
    );
    final total = DuesLiability(
      id: 'total',
      unitId: '14',
      period: 'Ekim–Kasım 2026',
      principalAmount: d('3000.00'),
      delayPenalty: d('122.50'),
      totalAmount: d('3122.50'),
      dueDate: DateTime(2026, 9, 15),
      status: DebtStatus.overdue,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PaymentCheckoutDialog(
          dues: total,
          siteName: 'Begonya Sitesi',
          unitDesc: unitLabel('A Blok', 1),
          openItems: [kasim, ekim],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '1000,50');
    await tester.pump();

    expect(
      find.textContaining('Ödeme sonrası kalan: ₺2.122,00'),
      findsOneWidget,
    );
    expect(
      find.textContaining('→ ₺122,50 gecikme tazminatı + ₺878,00 anapara'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Eylül 2026: gecikme ₺100,00 + anapara ₺878,00'),
      findsOneWidget,
    );
    expect(find.textContaining('Kasım 2026: gecikme ₺22,50'), findsOneWidget);
  });

  testWidgets('partial payment preview uses remaining principal per month', (
    tester,
  ) async {
    _phone(tester);
    final ekim = DuesLiability(
      id: 'due-partial-1',
      unitId: '14',
      period: 'Ekim 2026',
      principalAmount: d('500.00'),
      delayPenalty: Decimal.zero,
      totalAmount: d('100.00'),
      dueDate: DateTime(2026, 10, 15),
      status: DebtStatus.overdue,
    );
    final kasim = DuesLiability(
      id: 'due-partial-2',
      unitId: '14',
      period: 'Kasım 2026',
      principalAmount: d('100.00'),
      delayPenalty: Decimal.zero,
      totalAmount: d('100.00'),
      dueDate: DateTime(2026, 11, 15),
      status: DebtStatus.overdue,
    );
    final total = DuesLiability(
      id: 'total-partial',
      unitId: '14',
      period: 'Ekim–Kasım 2026',
      principalAmount: d('600.00'),
      delayPenalty: Decimal.zero,
      totalAmount: d('200.00'),
      dueDate: DateTime(2026, 10, 15),
      status: DebtStatus.overdue,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PaymentCheckoutDialog(
          dues: total,
          siteName: 'Begonya Sitesi',
          unitDesc: unitLabel('A Blok', 1),
          openItems: [kasim, ekim],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '150,00');
    await tester.pump();

    expect(find.textContaining('Ekim 2026: anapara ₺100,00'), findsOneWidget);
    expect(find.textContaining('Kasım 2026: anapara ₺50,00'), findsOneWidget);
  });

  testWidgets(
    'showPaymentDialog ignores capital installments when deriving monthly top-up chips',
    (tester) async {
      _phone(tester);
      final controller = DashboardController(
        startAuthenticated: true,
        isTestMode: true,
      )..loadTestFixtures();
      final unitId = controller.activeUnit.id;
      final paidZero = DuesLiability(
        id: 'due-zero',
        unitId: unitId,
        period: 'Kasım 2026',
        principalAmount: Decimal.zero,
        delayPenalty: Decimal.zero,
        totalAmount: Decimal.zero,
        dueDate: DateTime(2026, 11, 15),
        status: DebtStatus.paid,
      );
      controller.setDuesForTesting([
        DuesLiability(
          id: 'due-monthly',
          unitId: unitId,
          period: 'Ekim 2026',
          principalAmount: d('1500.00'),
          delayPenalty: Decimal.zero,
          totalAmount: Decimal.zero,
          dueDate: DateTime(2026, 10, 15),
          status: DebtStatus.paid,
          expenseType: ExpenseType.operationalDues,
        ),
        DuesLiability(
          id: 'due-capital',
          unitId: unitId,
          period: 'Çatı Yalıtımı: Taksit 1/2',
          principalAmount: d('5000.00'),
          delayPenalty: Decimal.zero,
          totalAmount: Decimal.zero,
          dueDate: DateTime(2026, 12, 1),
          status: DebtStatus.paid,
          expenseType: ExpenseType.capitalDues,
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPaymentDialog(context, controller, paidZero),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('1 ay (₺1.500,00)'), findsOneWidget);
      expect(find.text('3 ay (₺4.500,00)'), findsOneWidget);
      expect(find.textContaining('5.000,00'), findsNothing);
    },
  );

  testWidgets(
    'advance preview shows calendar range when next accrual month is known',
    (tester) async {
      _phone(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: PaymentCheckoutDialog(
            dues: _dues(total: '0', penalty: '0', status: DebtStatus.paid),
            siteName: 'Begonya Sitesi',
            unitDesc: unitLabel('A Blok', 1),
            monthlyDue: d('1500.00'),
            nextAccrualMonth: DateTime(2026, 12),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('yaklaşık 1 aylık aidatı karşılar: Aralık 2026'),
        findsOneWidget,
      );

      await tester.tap(find.text('3 ay (₺4.500,00)'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'yaklaşık 3 aylık aidatı karşılar: Aralık 2026–Şubat 2027',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('the period line on the pay screen wraps instead of truncating', (
    tester,
  ) async {
    await _pumpCheckout(tester, _dues());
    final line = tester.renderObject<RenderParagraph>(
      find.textContaining('Aidat Ana Parası'),
    );
    expect(line.overflow, isNot(TextOverflow.ellipsis));
    expect(line.didExceedMaxLines, isFalse);
  });

  // covers: SC-09-03-05
  testWidgets('the debt detail has a short subtitle and a pay action', (
    tester,
  ) async {
    await _openDetail(tester, _dues());
    expect(
      find.text('Eylül 2026 • yasal gecikme tazminatı, aylık %5'),
      findsOneWidget,
    );
    expect(find.text('Kapat'), findsOneWidget);

    await tester.tap(find.text('Öde'));
    await tester.pumpAndSettle();
    expect(find.byType(PaymentCheckoutDialog), findsOneWidget);
    expect(find.text('Aidat Borç Detayı'), findsNothing);
  });

  // covers: SC-09-03-06
  testWidgets('a paid month shows what was paid, delay fee included', (
    tester,
  ) async {
    await _openDetail(
      tester,
      _dues(
        penalty: '0',
        total: '0',
        paidPenalty: '22.50',
        status: DebtStatus.paid,
      ),
    );
    expect(find.text('₺1.522,50'), findsOneWidget);
    expect(find.text('₺22,50 gecikme dahil'), findsOneWidget);
  });

  test('the dashboard keeps the delay fee paid on a paid month', () {
    final snapshot = ResidentDashboardSnapshot.fromJson({
      'dues': [
        {
          'id': '1',
          'period': 'Eylül 2026',
          'principal_amount': '1500.00',
          'delay_penalty': '0',
          'paid_penalty': '22.50',
          'total_amount': '0',
          'due_date': '2026-09-15',
          'status': 'PAID',
        },
      ],
    }, '14');
    expect(snapshot.dues.single.paidPenalty, d('22.50'));
  });

  testWidgets('statement aging buckets are labelled as principal-only', (
    tester,
  ) async {
    final previous = ApiClient.transport;
    addTearDown(() => ApiClient.transport = previous);
    ApiClient.transport = MockClient(
      (request) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'unit_id': '14',
            'unit_label': 'A Blok D:14',
            'as_of': '2026-12-25',
            'debtors': [
              {
                'debtor_type': 'TENANT',
                'name': 'Deniz Kiracı',
                'current_due': '1500.00',
                'overdue_1_30_days': '3000.00',
                'overdue_31_60_days': '0.00',
                'overdue_61_90_days': '0.00',
                'overdue_90_plus_days': '0.00',
                'principal_outstanding': '4500.00',
                'penalty_outstanding': '182.50',
                'total_outstanding': '4682.50',
                'advance_balance': '0.00',
                'open_items': <Object?>[],
              },
            ],
            'receipts': <Object?>[],
          }),
        ),
        200,
      ),
    );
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

    // covers: SC-09-03-13
    expect(
      find.text('Anapara yaşlandırması (gecikme tazminatı hariç)'),
      findsOneWidget,
    );
    expect(find.text('Vadesi gelmemiş'), findsOneWidget);
    expect(find.text('1–30 gün'), findsOneWidget);
    expect(find.text('31–60 gün'), findsNothing);
    expect(find.text('61–90 gün'), findsNothing);
    expect(find.text('90+ gün'), findsNothing);
    expect(
      find.textContaining('Dairenin toplam borcu: ₺4.682,50'),
      findsOneWidget,
    );
    expect(find.text('₺4.500,00'), findsOneWidget);
    expect(find.text('₺182,50'), findsOneWidget);
    expect(find.text('₺4.682,50'), findsOneWidget);
  });

  testWidgets(
    'statement headline labels the total as the flat total with former parties',
    (tester) async {
      final previous = ApiClient.transport;
      addTearDown(() => ApiClient.transport = previous);
      ApiClient.transport = MockClient(
        (request) async => http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'unit_id': '14',
              'unit_label': 'A Blok D:14',
              'as_of': '2026-12-25',
              'debtors': [
                {
                  'debtor_type': 'TENANT',
                  'name': 'Deniz Kiracı',
                  'total_outstanding': '1500.00',
                  'advance_balance': '50.00',
                  'open_items': <Object?>[],
                },
                {
                  'debtor_type': 'OWNER',
                  'name': 'Önceki Malik',
                  'is_former': true,
                  'total_outstanding': '500.00',
                  'advance_balance': '0.00',
                  'open_items': <Object?>[],
                },
              ],
              'receipts': <Object?>[],
            }),
          ),
          200,
        ),
      );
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

      expect(
        find.textContaining('Dairenin toplam borcu: ₺2.000,00'),
        findsOneWidget,
      );
      expect(find.text('Önceki Malik · Önceki malik'), findsOneWidget);
    },
  );

  testWidgets('statement aging label omits penalty note when penalty is zero', (
    tester,
  ) async {
    final previous = ApiClient.transport;
    addTearDown(() => ApiClient.transport = previous);
    ApiClient.transport = MockClient(
      (request) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'unit_id': '14',
            'unit_label': 'A Blok D:14',
            'as_of': '2026-12-25',
            'debtors': [
              {
                'debtor_type': 'TENANT',
                'name': 'Deniz Kiracı',
                'current_due': '1500.00',
                'overdue_1_30_days': '0.00',
                'overdue_31_60_days': '0.00',
                'overdue_61_90_days': '0.00',
                'overdue_90_plus_days': '0.00',
                'principal_outstanding': '1500.00',
                'penalty_outstanding': '0.00',
                'total_outstanding': '1500.00',
                'advance_balance': '0.00',
                'open_items': <Object?>[],
              },
            ],
            'receipts': <Object?>[],
          }),
        ),
        200,
      ),
    );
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

    expect(find.text('Anapara yaşlandırması'), findsOneWidget);
    expect(
      find.text('Anapara yaşlandırması (gecikme tazminatı hariç)'),
      findsNothing,
    );
  });
}
