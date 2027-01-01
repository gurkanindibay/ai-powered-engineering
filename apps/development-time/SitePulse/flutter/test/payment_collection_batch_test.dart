@Tags(['finance', 'core'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/ui/features/payments/widgets/manual_payment_preview_panel.dart';
import 'package:sitepulse/ui/payments/finance/finance_workflow.dart';
import 'package:sitepulse/ui/payments/resident_statement_page.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(json.encode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _receipt(String number, String channel, String change) => {
  'receipt_number': number,
  'receipt_type': 'COLLECTION',
  'issued_at': '2026-11-19T09:00:00Z',
  'payer_role': 'OWNER',
  'payment_channel': channel,
  'total_amount': change.replaceFirst('-', ''),
  'reversed': false,
  'advance_change': change,
};

void main() {
  testWidgets('the statement lists what moved the advance balance', (
    tester,
  ) async {
    // covers: SC-11-05-94
    ApiClient.transport = MockClient(
      (request) async => _json({
        'unit_id': '14',
        'unit_label': 'A Blok D:14',
        'as_of': '2026-11-19',
        'debtors': <Object?>[],
        'receipts': [
          _receipt('TAH-2026-000012', 'INTER_LEDGER', '-1500.00'),
          _receipt('TAH-2026-000011', 'CREDIT_CARD', '4500.00'),
        ],
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const ResidentStatementPage(
          unitId: '14',
          subtitle: 'A Blok D:14',
          staffView: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('statement_advance_movements')),
      findsOneWidget,
    );
    expect(find.text('Avanstan mahsup'), findsOneWidget);
    // covers: SC-09-04-22
    expect(find.textContaining('Avans yükleme ·'), findsNWidgets(2));
    expect(find.textContaining('Avans yükleme · ₺4.500,00'), findsNWidgets(2));
    expect(find.textContaining('-₺1.500,00'), findsOneWidget);
    expect(find.textContaining('+₺4.500,00'), findsOneWidget);
  });

  testWidgets(
    'the statement shows a cancelled month and correction advance credit',
    (tester) async {
      ApiClient.transport = MockClient(
        (request) async => _json({
          'unit_id': '14',
          'unit_label': 'A Blok D:14',
          'as_of': '2027-01-02',
          'debtors': [
            {
              'debtor_type': 'OWNER',
              'name': 'Deniz Yılmaz',
              'total_outstanding': '0',
              'open_items': <Object?>[],
              'timeline': [
                {
                  'due_id': 'dec-cancelled',
                  'period': 'Aralık 2026',
                  'expense_type': 'OPERATIONAL_DUES',
                  'due_date': '2026-12-10',
                  'principal_charged': '1250.50',
                  'penalty_charged': '22.52',
                  'paid': '500.00',
                  'outstanding': '0',
                  'running_balance': '0',
                  'cancelled': true,
                },
              ],
            },
          ],
          'receipts': [_receipt('TAH-2026-000012', 'INTER_LEDGER', '-500.00')],
          'advance_credits': [
            {
              'reference': 'KOR-4',
              'period': 'Aralık 2026',
              'debtor_type': 'OWNER',
              'amount': '500.00',
              'credited_at': '2027-01-02T09:00:00Z',
            },
          ],
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const ResidentStatementPage(
            unitId: '14',
            subtitle: 'A Blok D:14',
            staffView: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Aralık 2026'), findsOneWidget);
      expect(find.text('İptal'), findsOneWidget);
      expect(find.text('Düzeltme alacağı'), findsOneWidget);
      expect(find.textContaining('+₺500,00'), findsOneWidget);
      expect(find.textContaining('-₺500,00'), findsOneWidget);
    },
  );

  testWidgets('the open item shows the effective due date after approval', (
    tester,
  ) async {
    ApiClient.transport = MockClient(
      (request) async => _json({
        'unit_id': '14',
        'unit_label': 'A Blok D:14',
        'as_of': '2026-11-19',
        'debtors': [
          {
            'debtor_type': 'TENANT',
            'name': 'Yeni Kiracı',
            'total_outstanding': '600.00',
            'open_items': [
              {
                'due_id': 'nov-new',
                'period': 'Kasım 2026',
                'expense_type': 'OPERATIONAL_DUES',
                'due_date': '2026-11-10',
                'effective_due_date': '2026-11-19',
                'charge_created_late': true,
                'days_overdue': 0,
                'principal_outstanding': '600.00',
                'penalty_outstanding': '0.00',
                'total_outstanding': '600.00',
              },
            ],
          },
        ],
        'receipts': <Object?>[],
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const ResidentStatementPage(
          unitId: '14',
          subtitle: 'A Blok D:14',
          staffView: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('vade 19.11.2026'), findsOneWidget);
    expect(find.textContaining('vade 10.11.2026'), findsNothing);
  });

  testWidgets('the statement lists a paid exit refund', (tester) async {
    // covers: SC-11-05-99
    ApiClient.transport = MockClient(
      (request) async => _json({
        'unit_id': '14',
        'unit_label': 'A Blok D:14',
        'as_of': '2026-11-19',
        'debtors': <Object?>[],
        'receipts': [_receipt('TAH-2026-000011', 'CREDIT_CARD', '377.50')],
        'advance_payouts': [
          {
            'debtor_type': 'TENANT',
            'amount': '377.50',
            'paid_at': '2026-11-19T09:00:00Z',
            'payment_reference': 'bank-1',
          },
        ],
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const ResidentStatementPage(
          unitId: '14',
          subtitle: 'A Blok D:14',
          staffView: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Avans iadesi'), findsOneWidget);
    expect(find.textContaining('-₺377,50'), findsOneWidget);
  });

  testWidgets('general collection names the closed month it would settle', (
    tester,
  ) async {
    // covers: SC-11-07-99
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ManualPaymentPreviewPanel(
              changes: changes,
              signature: () => 'one',
              load: () async => ManualPaymentPreviewDto.fromJson({
                'items': [
                  {
                    'due_id': '1',
                    'period': 'Eylül 2026',
                    'debtor_type': 'OWNER',
                    'remaining': '1675.00',
                    'applied_principal': '1675.00',
                  },
                ],
                'advance': '0.00',
              }),
              onClosedMonth: () {},
              closedNotice: (periods) =>
                  periods.contains('Eylül 2026') ? 'Eylül 2026 kapalı' : null,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('payment_manual_preview_closed_month')),
      findsOneWidget,
    );
    expect(find.text('Eylül 2026 kapalı'), findsOneWidget);
  });

  test('finance dates read as GG.AA.YYYY and still accept ISO text', () {
    expect(financeDate('19.11.2026'), DateTime(2026, 11, 19));
    expect(financeDate('2026-11-19'), DateTime(2026, 11, 19));
    expect(financeDate('31.02.2026'), isNull);
    expect(financeDateText(DateTime(2026, 3, 5)), '05.03.2026');
  });

  test('an advance offset row does not read as money paid in', () {
    final row = AccountTransactionItem.fromJson({
      'title': 'Avanstan mahsup',
      'amount': '1500.00',
      'is_credit': true,
      'is_advance_offset': true,
    });

    expect(row.amount, Decimal.parse('1500.00'));
    expect(row.amountStr, startsWith('-'));
  });
}
