@Tags(['ui'])
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:sitepulse/ui/payments/finance/ledger_workflows.dart';
import 'package:sitepulse_data/data/repositories/api_payments_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/ui/payments/finance_hub_page.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_payments_phase2_repository.dart';
import 'package:sitepulse_data/data/repositories/api_payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

const _vendor = {
  'id': 17,
  'name': 'Aydın Elektrik',
  'tax_id': '0010180009',
  'active': true,
};
const _step = {'day_offset': 3, 'channel': 'PUSH', 'kind': 'REMINDER'};

Finder _id(String id) => find.byKey(Key(id));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _field(WidgetTester tester, String label, String text) async {
  final finder = find.ancestor(
    of: find.text(label),
    matching: find.byType(TextFormField),
  );
  await tester.ensureVisible(finder);
  await tester.enterText(finder, text);
  await tester.pumpAndSettle();
}

Future<void> _select(
  WidgetTester tester,
  String label,
  String selected, [
  String current = 'Seç',
]) async {
  final decorator = find.ancestor(
    of: find.text(label),
    matching: find.byType(InputDecorator),
  );
  await _tap(
    tester,
    find.descendant(of: decorator, matching: find.text(current)),
  );
  await _tap(tester, find.text(selected));
}

Future<void> _hub(
  WidgetTester tester,
  FinanceSection section,
  Future<http.Response> Function(http.Request) handle, {
  bool auditor = false,
  bool accountant = false,
  bool hasAccountant = false,
  int? initialCaseId,
  List<Map<String, dynamic>> cases = const [],
}) async {
  tester.view.physicalSize = const Size(900, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = SitePulseApiClient(
    baseUrlOverride: 'https://example.test',
    transport: MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/collections/cases') {
        return _json(cases);
      }
      if (request.method == 'GET' &&
          [
            '/api/v1/accounting/expenses',
            '/api/v1/collections/cases',
            '/api/v1/payment-plans',
            '/api/v1/adjustments',
            '/api/v1/kvkk/access-log',
          ].contains(request.url.path))
        return _json([]);
      if (request.method == 'GET' && request.url.path == '/api/v1/site-mode')
        return _json({'mode': 'STANDARD', 'has_accountant': hasAccountant});
      return handle(request);
    }),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FinanceHubView(
            repository: ApiPaymentsPhase3Repository(client: client),
            loadDues: (unit) async {
              expect(unit, '4');
              return ResidentStatement.fromJson({
                'unit_id': '4',
                'debtors': [
                  {
                    'name': 'Deniz Yılmaz',
                    'open_items': [
                      {
                        'due_id': '29',
                        'period': '2026-10',
                        'days_overdue': 15,
                        'principal_outstanding': '135.40',
                        'penalty_outstanding': '5.45',
                        'total_outstanding': '140.85',
                      },
                    ],
                  },
                ],
              });
            },
            readOnly: auditor,
            accountant: accountant,
            initialSection: section,
            initialCaseId: initialCaseId,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> _body(http.Request request) =>
    jsonDecode(request.body) as Map<String, dynamic>;

void main() {
  // covers: SC-11-15-18
  testWidgets(
    'a debtor case link opens its file before other collections tools',
    (tester) async {
      Map<String, dynamic> caseRow(int id, String name) => {
        'id': id,
        'unit_label': 'A Blok D:$id',
        'debtor_type': 'OWNER',
        'debtor_name': name,
        'status': 'REMINDED',
        'outstanding': '2400.00',
        'evidence_ready': true,
      };
      await _hub(
        tester,
        FinanceSection.collections,
        (_) async => _json([]),
        initialCaseId: 12,
        cases: [caseRow(11, 'First owner'), caseRow(12, 'Selected owner')],
      );
      expect(find.textContaining('Selected owner'), findsOneWidget);
      expect(find.textContaining('First owner'), findsNothing);
      await _tap(tester, find.text('Tüm takip dosyalarını göster'));
      expect(find.textContaining('First owner'), findsOneWidget);
    },
  );

  _assemblyCta();

  // covers: SC-11-10-04
  test('the waiver picker reads the finance open-dues route', () async {
    final client = SitePulseApiClient(
      baseUrlOverride: 'https://example.test',
      transport: MockClient((request) async {
        expect(request.url.path, '/api/v1/collections/open-dues/4');
        return _json({'unit_id': '4', 'debtors': []});
      }),
    );
    await ApiPaymentsPhase2Repository(client: client).openDues('4');
  });

  // covers: SC-11-07-04
  testWidgets('creates a vendor and an expense and edits the approval limit', (
    tester,
  ) async {
    final vendors = <Map<String, dynamic>>[];
    final writes = <String, Map<String, dynamic>>{};
    await _hub(tester, FinanceSection.expenses, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', '/api/v1/accounting/vendors'):
          return _json(vendors);
        case ('POST', '/api/v1/accounting/vendors'):
          writes['vendor'] = _body(request);
          vendors.add(_vendor);
          return _json(_vendor);
        case ('POST', '/api/v1/accounting/expenses'):
          writes['expense'] = _body(request);
          return _json({});
        case ('GET', '/api/v1/accounting/approval-policy'):
          return _json({'manager_limit': '1500.25'});
        case ('PUT', '/api/v1/accounting/approval-policy'):
          writes['policy'] = _body(request);
          return _json({});
        default:
          fail('Unexpected request ${request.method} ${request.url}');
      }
    });
    await _tap(tester, _id('finance_vendors'));
    await _tap(tester, _id('finance_new_vendor'));
    await _field(tester, 'Tedarikçi adı *', 'Aydın Elektrik');
    await _field(tester, 'Vergi numarası *', '0010180009');
    await _tap(tester, _id('finance_form_submit'));
    expect(find.text('Aydın Elektrik'), findsOneWidget);
    expect(writes['vendor']?['tax_id'], '0010180009');
    await _tap(tester, find.byTooltip('Geri Dön'));

    await _tap(tester, _id('finance_new_expense'));
    await _select(tester, 'Tedarikçi *', 'Aydın Elektrik · 0010180009');
    await _field(tester, 'Fatura numarası *', 'INV-01');
    await _field(tester, 'Fatura tarihi *', '2026-10-11');
    await _select(tester, 'Gider kategorisi *', 'Temizlik');
    await _field(tester, 'Net tutar *', '1250,14');
    await _field(tester, 'KDV *', '250,03');
    await _tap(tester, _id('finance_form_submit'));
    expect(writes['expense'], containsPair('vendor_id', 17));
    expect(writes['expense'], containsPair('net_amount', '1250.14'));
    expect(writes['expense'], containsPair('vat_amount', '250.03'));

    await _tap(tester, _id('finance_expense_policy'));
    await _field(tester, 'Yönetici limiti', '0');
    await _tap(tester, _id('finance_form_submit'));
    expect(writes['policy'], {'manager_limit': '0.00'});
  });

  // covers: SC-07-25-29
  // covers: SC-11-07-17
  testWidgets('a read-only invoice limit is labelled with its amount', (
    tester,
  ) async {
    await _hub(
      tester,
      FinanceSection.expenses,
      (request) async => switch ((request.method, request.url.path)) {
        ('GET', '/api/v1/accounting/approval-policy') => _json({
          'manager_limit': '1500.25',
        }),
        ('GET', '/api/v1/accounting/vendors') => _json(const <Object>[]),
        _ => fail('Unexpected request ${request.method} ${request.url}'),
      },
      auditor: true,
    );
    await _tap(tester, _id('finance_expense_policy'));
    expect(find.widgetWithText(ListTile, 'Fatura onay limiti'), findsOneWidget);
    expect(find.text('₺1.500,25'), findsOneWidget);
    expect(find.text('Salt okunur'), findsOneWidget);
  });

  // covers: SC-11-07-16
  testWidgets('finance desk tabs stay in one horizontal row on a phone', (
    tester,
  ) async {
    await _hub(tester, FinanceSection.expenses, (_) async => _json([]));
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    await tester.pumpAndSettle();
    final tabs = [
      'finance_tab_expenses',
      'finance_tab_collections',
      'finance_tab_ledger',
      'finance_tab_requests',
    ];
    final top = tester.getTopLeft(find.byKey(Key(tabs.first))).dy;
    for (final id in tabs.skip(1)) {
      final finder = find.byKey(Key(id));
      if (finder.evaluate().isNotEmpty) {
        expect(tester.getTopLeft(finder).dy, closeTo(top, 0.5), reason: id);
      }
    }
    final scroller = find.ancestor(
      of: find.byKey(const Key('finance_tab_expenses')),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal,
      ),
    );
    expect(scroller, findsWidgets);
  });

  // covers: SC-11-07-05
  testWidgets(
    'posts balanced journal lines and opens budget and reserve reports',
    (tester) async {
      Map<String, dynamic>? posted;
      await _hub(tester, FinanceSection.ledger, (request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', '/api/v1/accounting/trial-balance'):
            return _json({'rows': [], 'balanced': true});
          case ('GET', '/api/v1/accounting/journal'):
            return _json(
              posted == null
                  ? []
                  : [
                      {
                        'date': '2026-10-11',
                        'source': 'MANUAL',
                        'reference': 'YEV-1',
                        'description': posted!['description'],
                        'lines': [],
                      },
                    ],
            );
          case ('GET', '/api/v1/accounting/chart'):
            return _json([
              {'code': '100', 'name': 'Kasa'},
              {'code': '102', 'name': 'Banka'},
            ]);
          case ('POST', '/api/v1/accounting/journal'):
            posted = _body(request);
            return _json({});
          case ('GET', '/api/v1/accounting/budget-vs-actual'):
            return _json({
              'fiscal_year': int.parse(request.url.queryParameters['year']!),
              'total_budgeted': '500.00',
              'total_actual': '10.00',
              'rows': [],
            });
          case ('GET', '/api/v1/accounting/reserve-fund'):
            return _json({
              'fiscal_year': int.parse(request.url.queryParameters['year']!),
              'target': '600.00',
              'allocated': '150.00',
              'used': '25.00',
              'balance': '125.00',
            });
          default:
            fail('Unexpected request ${request.method} ${request.url}');
        }
      });
      await _tap(tester, _id('finance_journal'));
      await _tap(tester, _id('finance_new_journal'));
      // covers: SC-07-28-13
      await _tap(tester, find.text('Genel'));
      expect(find.text('Yedek akçe ayırma'), findsOneWidget);
      expect(find.text('Açılış'), findsNothing);
      await _tap(tester, find.text('Genel').last);
      await _field(tester, 'Kayıt açıklaması', 'Banka aktarımı');
      final choices = find.widgetWithText(TextButton, 'Seç');
      await _tap(tester, choices.first);
      await _tap(tester, find.text('100 · Kasa'));
      await _tap(tester, choices);
      await _tap(tester, find.text('102 · Banka'));
      await _field(tester, 'Borç tutarı', '1725,18');
      await _field(tester, 'Alacak tutarı', '1725,10');
      await _tap(tester, _id('finance_form_submit'));
      expect(posted, isNull);
      await _field(tester, 'Alacak tutarı', '1725,18');
      await _tap(tester, _id('finance_form_submit'));
      expect(posted!['lines'], [
        {'account_code': '100', 'debit': '1725.18', 'credit': '0.00'},
        {'account_code': '102', 'debit': '0.00', 'credit': '1725.18'},
      ]);
      expect(find.text('Banka aktarımı'), findsOneWidget);
      await _tap(tester, find.byTooltip('Geri Dön'));
      expect(_id('finance_ledger_assembly_link'), findsOneWidget);
      await _tap(tester, _id('finance_budget_report'));
      await _field(tester, 'Mali yıl', '2025');
      await _tap(tester, _id('finance_report_load'));
      expect(find.textContaining('2025 · Toplam bütçe'), findsOneWidget);
      await _tap(tester, find.byTooltip('Geri Dön'));
      await _tap(tester, _id('finance_reserve_report'));
      expect(find.textContaining('Bakiye'), findsOneWidget);
    },
  );

  // covers: SC-11-04-04
  testWidgets('edits dunning intervals, reads the log and downloads a notice', (
    tester,
  ) async {
    Map<String, dynamic>? saved;
    String? pdfId;
    await _hub(tester, FinanceSection.collections, (request) async {
      switch ((request.method, request.url.path)) {
        case ('GET', '/api/v1/dunning/policy'):
          return _json({
            'enabled': true,
            'steps': [_step],
          });
        case ('PUT', '/api/v1/dunning/policy'):
          saved = _body(request);
          return _json({});
        case ('GET', '/api/v1/dunning/actions'):
          return _json([
            {
              'id': 1,
              'due_id': '29',
              'unit_label': 'A Blok D:4',
              'debtor_name': 'Ayşe Demir',
              'period': 'Eylül 2026',
              'executed_on': '2026-10-15',
              'kind': 'IHTARNAME',
              'channel': 'PUSH',
              'outcome': 'SENT',
            },
          ]);
        case ('GET', '/api/v1/dunning/notice-letter/29'):
          pdfId = request.url.pathSegments.last;
          return http.Response('%PDF', 200);
        default:
          fail('Unexpected request ${request.method} ${request.url}');
      }
    });
    await _tap(tester, _id('finance_dunning_policy'));
    await _field(tester, '1. adımın gecikme günü', '4');
    await _tap(tester, _id('finance_dunning_add_step'));
    final added = find.widgetWithText(TextFormField, '2. adımın gecikme günü');
    expect(tester.widget<TextFormField>(added).controller!.text, isEmpty);
    await _field(tester, '2. adımın gecikme günü', '5');
    await _tap(tester, _id('finance_form_submit'));
    expect(saved?['steps'], [
      {..._step, 'day_offset': 4},
      {..._step, 'day_offset': 5},
    ]);

    await _tap(tester, _id('finance_dunning_history'));
    expect(
      find.text(
        '15.10.2026 · Gönderildi · A Blok D:4 · Ayşe Demir · Eylül 2026',
      ),
      findsOneWidget,
    );
    await _tap(tester, find.byTooltip('İhtarname PDF'));
    expect(pdfId, '29');
  });

  // covers: SC-11-02-05
  testWidgets(
    'reviews and changes retention, then confirms an expired-record purge',
    (tester) async {
      var months = 24;
      var purges = 0;
      Map<String, dynamic> review() => {
        'purged': purges == 0 ? 0 : 2,
        'rows': [
          {
            'category': 'ACCESS_LOG',
            'retention_months': months,
            'records_past_retention': purges == 0 ? 2 : 0,
            'purgeable': true,
          },
        ],
      };
      await _hub(tester, FinanceSection.kvkk, (request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', '/api/v1/kvkk/retention'):
            return _json(review());
          case ('PUT', '/api/v1/kvkk/retention'):
            expect(_body(request)['category'], 'ACCESS_LOG');
            months = _body(request)['retention_months'] as int;
            return _json({});
          case ('POST', '/api/v1/kvkk/retention/purge'):
            purges++;
            return _json(review());
          default:
            fail('Unexpected request ${request.method} ${request.url}');
        }
      });
      await _tap(tester, _id('finance_kvkk_retention'));
      expect(find.textContaining('24 ay · 2'), findsOneWidget);
      await _tap(tester, find.byTooltip('Süreyi düzenle'));
      await _field(tester, 'Saklama süresi (ay)', '30');
      await _tap(tester, _id('finance_form_submit'));
      expect(months, 30);
      await _tap(tester, _id('finance_retention_purge'));
      expect(purges, 0);
      await _tap(tester, _id('finance_retention_confirm_purge'));
      expect(purges, 1);
      expect(find.text('2 kayıt temizlendi.'), findsOneWidget);
    },
  );

  // covers: SC-11-10-04
  testWidgets(
    'submits a manager waiver and an accountant write-off for approval',
    (tester) async {
      final requests = <Map<String, dynamic>>[];
      Future<http.Response> route(http.Request request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', '/api/v1/collections/workspace'):
            return _json({
              'rows': [
                {'unit_id': '4', 'unit_label': 'A Blok 4'},
              ],
            });
          case ('POST', '/api/v1/adjustments'):
            final body = _body(request);
            requests.add(body);
            return _json({});
          default:
            fail('Unexpected request ${request.method} ${request.url}');
        }
      }

      await _hub(tester, FinanceSection.collections, route);
      await _tap(tester, _id('finance_request_adjustment'));
      await _tap(tester, find.text('Gecikme tazminatından vazgeçme'));
      await _tap(tester, find.text('A Blok 4'));
      await _tap(tester, find.text('2026-10 · Deniz Yılmaz'));
      // covers: SC-11-10-30
      await _field(tester, 'Talep tutarı', '999999');
      await tester.pumpAndSettle();
      expect(find.text('Tutar açık tutarı aşamaz.'), findsOneWidget);
      await _field(tester, 'Talep tutarı', '');
      await tester.pumpAndSettle();
      expect(find.text('Tutar açık tutarı aşamaz.'), findsNothing);
      await _field(tester, 'Talep tutarı', '4,25');
      await _field(tester, 'Gerekçe', 'Kurul kararı');
      await _tap(tester, _id('finance_form_submit'));
      expect(requests.single, {
        'due_id': '29',
        'kind': 'PENALTY_WAIVER',
        'reason': 'Kurul kararı',
        'amount': '4.25',
      });

      await tester.pumpWidget(const SizedBox());
      await _hub(tester, FinanceSection.collections, route, accountant: true);
      expect(_id('finance_dunning_policy'), findsNothing);
      expect(_id('finance_tab_kvkk'), findsNothing);
      // The accountant follows their own correction requests (#1781).
      expect(_id('finance_tab_corrections'), findsOneWidget);
      await _tap(tester, _id('finance_request_adjustment'));
      await _tap(tester, find.text('Anapara silme'));
      // #1842: the accountant picks the debt; no internal reference is typed.
      await _tap(tester, find.text('A Blok 4'));
      await _tap(tester, find.text('2026-10 · Deniz Yılmaz'));
      expect(find.text('Borç referansı'), findsNothing);
      expect(find.textContaining('· Açık tutar'), findsOneWidget);
      await _field(tester, 'Gerekçe', 'Yönetim kararı');
      await _tap(tester, _id('finance_form_submit'));
      expect(requests.last, {
        'due_id': '29',
        'kind': 'PRINCIPAL_WRITE_OFF',
        'reason': 'Yönetim kararı',
      });
    },
  );

  // covers: SC-11-10-05
  testWidgets(
    'a manager on a site with an accountant is told who files waivers',
    (tester) async {
      await _hub(tester, FinanceSection.collections, (request) async {
        return _json({'rows': []});
      }, hasAccountant: true);
      await tester.pumpAndSettle();
      expect(_id('finance_request_adjustment'), findsNothing);
      expect(
        find.text('Vazgeçme ve silme taleplerini sitenin muhasebecisi açar.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('auditors can read dunning actions without mutation affordances', (
    tester,
  ) async {
    await _hub(tester, FinanceSection.collections, (request) async {
      expect(request.url.path, '/api/v1/dunning/actions');
      return _json([]);
    }, auditor: true);
    expect(_id('finance_dunning_policy'), findsNothing);
    expect(_id('finance_dunning_notice'), findsNothing);
    expect(_id('finance_request_adjustment'), findsNothing);
    await _tap(tester, _id('finance_dunning_history'));
    expect(
      find.text(
        'Hatırlatma kaydı yok. Bu kayıtlar site yöneticisi tarafından eklenir.',
      ),
      findsOneWidget,
    );
  });

  // covers: SC-11-07-90
  testWidgets('the manager reaches both transfer approval queues', (
    tester,
  ) async {
    await _hub(tester, FinanceSection.requests, (request) async => _json([]));
    expect(_id('finance_seller_pays_queue'), findsOneWidget);
    expect(_id('finance_advance_exit_queue'), findsOneWidget);
  });

  testWidgets('a risky unit opens only its ledger entries, newest first', (
    tester,
  ) async {
    Map<String, Object> entry(String date, String unit, String text) => {
      'date': date,
      'source': 'ACCRUAL',
      'reference': 'R-$date',
      'description': text,
      'unit_id': unit,
      'unit_label': 'A-$unit',
      'lines': <Object>[],
    };
    await _hub(tester, FinanceSection.analytics, (request) async {
      if (request.url.path == '/api/v1/accounting/journal') {
        return _json([
          entry('2026-09-01', '5', 'Eylül'),
          entry('2026-11-01', '5', 'Kasım'),
          entry('2026-11-02', '6', 'Başka daire'),
        ]);
      }
      return _json({
        'months': <Object>[],
        'at_risk_units': [
          {
            'unit_id': '5',
            'unit_label': 'A-5',
            'score': 40,
            'tier': 'HIGH',
            'overdue_amount': '100.00',
          },
        ],
      });
    });
    await _tap(tester, _id('risk_A-5'));
    expect(find.text('Başka daire'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Kasım')).dy,
      lessThan(tester.getTopLeft(find.text('Eylül')).dy),
    );
    expect(find.textContaining('Tahakkuk'), findsWidgets);
  });

  testWidgets(
    'analytics shows the bank statement channel and explains the shares',
    (tester) async {
      await _hub(
        tester,
        FinanceSection.analytics,
        (request) async => _json({
          'months': <Object>[],
          'at_risk_units': <Object>[],
          'digital_share_percent': '0.0',
          'zero_touch_share_percent': '0.0',
          'channels': [
            {
              'channel': 'BANK_STATEMENT',
              'amount': '20000.00',
              'share_percent': '100.0',
            },
          ],
        }),
      );
      expect(
        find.textContaining('Banka Ekstresi · ₺20.000,00 (%100,0)'),
        findsOneWidget,
      );
      expect(find.textContaining('onayla eşleştirildiği'), findsOneWidget);
    },
  );

  // covers: SC-11-07-15
  testWidgets('the ledger offers the previous year account report', (
    tester,
  ) async {
    final currentYear = DateTime.now().year;
    final previousYear = currentYear - 1;
    final requestedYears = <String>[];
    await _hub(tester, FinanceSection.ledger, (request) async {
      if (request.url.path == '/api/v1/accounting/account-report') {
        requestedYears.add(request.url.queryParameters['year'] ?? '');
        return http.Response.bytes(
          [1, 2, 3],
          200,
          headers: {'content-type': 'application/pdf'},
        );
      }
      return _json({
        'rows': <Object>[],
        'total_debit': '0',
        'total_credit': '0',
        'balanced': true,
      });
    });
    expect(
      find.byKey(Key('finance_account_report_year_$previousYear')),
      findsOneWidget,
    );
    await _tap(tester, _id('finance_account_report_year_$previousYear'));
    expect(find.text('$previousYear hesap raporu (KMK 35)'), findsOneWidget);
    await _tap(tester, _id('finance_account_report_pdf'));
    expect(requestedYears, ['$previousYear']);
  });

  testWidgets('a trial balance row opens the movements of that account', (
    tester,
  ) async {
    Map<String, Object> entry(String code, String text) => {
      'date': '2026-11-01',
      'source': 'ACCRUAL',
      'reference': 'R-$code',
      'description': text,
      'lines': [
        {
          'account_code': code,
          'account_name': 'x',
          'debit': '5.00',
          'credit': '0',
        },
      ],
    };
    await _hub(tester, FinanceSection.ledger, (request) async {
      if (request.url.path == '/api/v1/accounting/journal') {
        return _json([
          entry('102', 'Banka hareketi'),
          entry('120', 'Diğer hesap'),
        ]);
      }
      return _json({
        'rows': [
          {
            'account_code': '102',
            'account_name': 'Bankalar',
            'debit': '5.00',
            'credit': '0',
            'balance': '5.00',
          },
        ],
        'total_debit': '5.00',
        'total_credit': '5.00',
        'balanced': true,
      });
    });
    await _tap(tester, _id('trial_balance_102'));
    expect(find.text('Banka hareketi'), findsOneWidget);
    expect(find.text('Diğer hesap'), findsNothing);
  });

  testWidgets(
    'a receipt drill-down shows allocation, channel and verification',
    (tester) async {
      final client = SitePulseApiClient(
        baseUrlOverride: 'https://example.test',
        transport: MockClient((request) async {
          if (request.url.path.endsWith('/reconciliation-queue')) {
            return _json([
              {
                'match_id': 'MATCH-1',
                'status_code': 'ONAYLANDI',
                'transaction': {
                  'transaction_id': 'T-1',
                  'date': '2026-11-01',
                  'amount': '1250.00',
                  'currency': 'TRY',
                  'description': 'A6 AIDAT EKIM',
                  'sender_name': 'E AYDIN',
                  'reference_no': 'EKSTRE-77',
                },
              },
            ]);
          }
          expect(request.url.path, '/api/v1/payments/receipts/TAH-2026-000009');
          expect(request.url.queryParameters.containsKey('site_id'), isFalse);
          return _json({
            'id': 9,
            'site_id': 13,
            'unit_id': 4,
            'receipt_number': 'TAH-2026-000009',
            'sequence_number': 9,
            'payer_name': 'Elif Aydın',
            'payer_role': 'OWNER',
            'total_amount': '1250.00',
            'payment_channel': 'BANK_STATEMENT',
            'channel_reference': 'EKSTRE-77',
            'allocated_principal': '1200.00',
            'allocated_penalty': '50.00',
            'allocated_advance': '0',
            'allocation_breakdown': [
              {
                'period': '2026-10',
                'expense_type': 'OPERATIONAL_DUES',
                'principal_paid': '1200.00',
                'penalty_paid': '50.00',
              },
            ],
            'verification_hash': 'abc123',
            'issued_at': '2026-11-01T10:00:00Z',
          });
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReceiptDrillDown(
                receiptNumber: 'TAH-2026-000009',
                canReadBankLines: true,
                repository: ApiPaymentsRepository(
                  client: client,
                  paymentsPhase3Repository: ApiPaymentsPhase3Repository(
                    client: client,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('EKSTRE-77'), findsOneWidget);
      expect(find.textContaining('A6 AIDAT EKIM'), findsOneWidget);
      expect(
        find.textContaining('2026-10 · ana para ₺1.200,00 · gecikme ₺50,00'),
        findsOneWidget,
      );
      expect(find.textContaining('abc123'), findsOneWidget);
    },
  );

  testWidgets('ReceiptDrillDown defaults canReadBankLines to false', (
    tester,
  ) async {
    final asked = <String>[];
    final client = SitePulseApiClient(
      baseUrlOverride: 'https://example.test',
      transport: MockClient((request) async {
        asked.add(request.url.path);
        if (request.url.path.endsWith('/reconciliation-queue')) {
          return _json({'error': 'Forbidden'}, 403);
        }
        return _json({
          'id': 9,
          'site_id': 13,
          'unit_id': 4,
          'receipt_number': 'TAH-2026-000009',
          'sequence_number': 9,
          'payer_name': 'Elif Aydın',
          'payer_role': 'OWNER',
          'total_amount': '1250.00',
          'payment_channel': 'BANK_STATEMENT',
          'channel_reference': 'EKSTRE-77',
          'allocated_principal': '1250.00',
          'allocated_penalty': '0',
          'allocated_advance': '0',
          'allocation_breakdown': <Object>[],
          'verification_hash': 'abc123',
          'issued_at': '2026-11-01T10:00:00Z',
        });
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReceiptDrillDown(
              receiptNumber: 'TAH-2026-000009',
              repository: ApiPaymentsRepository(
                client: client,
                paymentsPhase3Repository: ApiPaymentsPhase3Repository(
                  client: client,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('EKSTRE-77'), findsOneWidget);
    expect(
      asked.where((path) => path.endsWith('/reconciliation-queue')),
      isEmpty,
    );
  });
}

void _assemblyCta() {
  testWidgets('empty decisions book links to meeting creation', (tester) async {
    await _hub(tester, FinanceSection.assembly, (request) async => _json([]));
    expect(_id('finance_decision_add'), findsOneWidget);
    expect(find.text('Karar defteri boş'), findsOneWidget);
  });

  testWidgets(
    'auditor opening a journal receipt never requests reconciliation-queue',
    (tester) async {
      final asked = <String>[];
      tester.view.physicalSize = const Size(900, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = SitePulseApiClient(
        baseUrlOverride: 'https://example.test',
        transport: MockClient((request) async {
          asked.add(request.url.path);
          if (request.url.path == '/api/v1/accounting/trial-balance') {
            return _json({
              'total_debit': '1500.00',
              'total_credit': '1500.00',
              'balanced': true,
              'rows': <Object>[],
            });
          }
          if (request.url.path == '/api/v1/accounting/journal') {
            return _json([
              {
                'id': 'j-1',
                'date': '2026-11-19',
                'source': 'RECEIPT',
                'reference': 'TAH-2026-000001',
                'description': 'Banka tahsilatı',
                'unit_id': 'u-1',
                'unit_label': 'A Blok D:1',
                'lines': [
                  {
                    'account_code': '102',
                    'account_name': 'Bankalar',
                    'debit': '1500.00',
                    'credit': '0.00',
                  },
                  {
                    'account_code': '120',
                    'account_name': 'Alacaklar',
                    'debit': '0.00',
                    'credit': '1500.00',
                  },
                ],
              },
              {
                'id': 'j-2',
                'date': '2026-11-18',
                'source': 'ACCRUAL',
                'reference': '2',
                'description': 'Aidat tahakkuku',
                'unit_id': 'u-1',
                'unit_label': 'A Blok D:1',
                'lines': [
                  {
                    'account_code': '120',
                    'account_name': 'Alacaklar',
                    'debit': '1500.00',
                    'credit': '0.00',
                  },
                  {
                    'account_code': '600',
                    'account_name': 'Gelirler',
                    'debit': '0.00',
                    'credit': '1500.00',
                  },
                ],
              },
            ]);
          }
          if (request.url.path == '/api/v1/payments/receipts/TAH-2026-000001') {
            return _json({
              'id': 1,
              'site_id': 1,
              'unit_id': 1,
              'receipt_number': 'TAH-2026-000001',
              'sequence_number': 1,
              'payer_name': 'Ali Veli',
              'payer_role': 'OWNER',
              'total_amount': '1500.00',
              'payment_channel': 'BANK_STATEMENT',
              'channel_reference': 'REF-AUD5-001',
              'allocated_principal': '1500.00',
              'allocated_penalty': '0.00',
              'allocated_advance': '0.00',
              'allocation_breakdown': <Object>[],
              'verification_hash': 'hash123',
              'issued_at': '2026-11-19T10:00:00Z',
            });
          }
          if (request.url.path.endsWith('/reconciliation-queue')) {
            return _json({'error': 'Forbidden'}, 403);
          }
          return _json({});
        }),
      );
      final phase3 = ApiPaymentsPhase3Repository(client: client);
      final payments = ApiPaymentsRepository(
        client: client,
        paymentsPhase3Repository: phase3,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FinanceHubView(
                repository: phase3,
                payments: payments,
                readOnly: true,
                initialSection: FinanceSection.ledger,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _tap(tester, _id('finance_journal'));
      expect(
        find.byKey(const Key('finance_journal_filtered_summary')),
        findsOneWidget,
      );
      expect(find.textContaining('2 kayıt'), findsOneWidget);
      await _tap(tester, _id('finance_journal_type_RECEIPT'));
      expect(
        find.textContaining(
          '1 kayıt (1 tahsilat) · Filtreli bakiye: -₺1.500,00',
        ),
        findsOneWidget,
      );
      await _tap(tester, find.text('Banka tahsilatı'));
      await _tap(tester, _id('finance_receipt_TAH-2026-000001'));

      expect(find.textContaining('REF-AUD5-001'), findsOneWidget);
      expect(find.textContaining('hash123'), findsOneWidget);
      expect(
        asked.where((path) => path.endsWith('/reconciliation-queue')),
        isEmpty,
      );
    },
  );
}
