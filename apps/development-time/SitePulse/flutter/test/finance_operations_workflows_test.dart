@Tags(['finance', 'ui'])
library;

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/finance_operations/assembly_workflow.dart';
import 'package:sitepulse/ui/features/finance_operations/bank_workflows.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/features/finance_operations/company_workflow.dart';
import 'package:sitepulse/ui/navigation/app_routes.dart';
import 'package:sitepulse/ui/features/finance_operations/site_finance_workflows.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';

class _FinanceRepository implements FinanceOperationsRepository {
  FinanceRecord? saved;

  @override
  Future<List<FinanceRecord>> issueReports({String? unitId}) async => const [];

  @override
  Future<List<FinanceRecord>> announcements(String siteId) async => const [];

  @override
  Future<void> updateAnnouncement(int id, FinanceRecord body) async {}

  @override
  Future<void> withdrawAnnouncement(int id, String siteId) async {}

  @override
  Future<void> updateIssueReport(int id, FinanceRecord body) async {}

  List<FinanceRecord> unitRows = [
    {'id': 'unit-1', 'label': 'A Blok 1'},
  ];

  @override
  Future<List<FinanceRecord>> units() async => unitRows;

  @override
  Future<List<FinanceRecord>> leases() async => [];

  @override
  Future<FinanceRecord> jointExposure() async => {
    'total_claimable': '0',
    'legal_note': 'Kira sınırı',
    'rows': <FinanceRecord>[],
  };

  @override
  Future<void> saveLease(FinanceRecord body) async => saved = body;

  List<FinanceRecord>? heatPeriodRows;

  @override
  Future<List<FinanceRecord>> heatPeriods() async =>
      heatPeriodRows ??
      [
        {'id': 11, 'label': 'Kış dönemi'},
      ];

  @override
  Future<FinanceRecord> previewHeatPeriod(FinanceRecord body) async => {
    'total_amount': body['total_cost'],
    'shares': [
      {
        'unit_id': 'unit-1',
        'unit_label': 'A Blok D:1',
        'total_amount': body['total_cost'],
      },
    ],
  };

  String? floorArea;

  @override
  Future<List<FinanceRecord>> unitFloorAreas() async {
    floorAreaReads++;
    return [
      {
        'unit_id': 'unit-1',
        'unit_label': 'A Blok D:1',
        'floor_area_m2': floorArea,
      },
    ];
  }

  int floorAreaReads = 0;

  @override
  Future<void> setUnitFloorArea(FinanceRecord body) async => saved = body;

  Map<int, FinanceRecord> heatDetails = {};

  @override
  Future<FinanceRecord> heatPeriod(int id) async =>
      heatDetails[id] ??
      {
        'id': id,
        'status': 'DRAFT',
        'total_cost': '10.99',
        'due_date': '2026-02-01',
        'shares': heatShares,
        'readings': heatReadings,
      };

  List<FinanceRecord> heatShares = [];
  List<FinanceRecord> heatReadings = [];
  bool failHeatSave = false;

  @override
  Future<void> recordHeatReadings(int id, FinanceRecord body) async {
    if (failHeatSave) throw Exception('Save failed');
    saved = {'id': id, ...body};
  }

  @override
  Future<List<FinanceRecord>> meetings() async => [await meeting(22)];

  @override
  Future<FinanceRecord> meeting(int id) async => {
    'id': id,
    'status': 'HELD',
    'location': 'Toplantı salonu',
    'scheduled_at': '2026-01-15T10:00:00Z',
    'quorum': {
      'has_quorum': true,
      'units_present': 1,
      'units_total': 1,
      'land_share_present': 100,
      'land_share_total': 100,
    },
    'agenda': [
      {'id': 23, 'title': 'Yıllık bütçe', 'rule': 'SIMPLE', 'status': 'OPEN'},
    ],
    'attendance': [
      {'unit_id': 'unit-1', 'attendee_name': 'Katılımcı', 'is_proxy': false},
    ],
  };

  @override
  Future<void> createMeeting(FinanceRecord body) async => saved = body;

  @override
  Future<void> castVote(int id, FinanceRecord body) async =>
      saved = {'id': id, ...body};

  @override
  Future<List<FinanceRecord>> feeds() async => [
    {
      'id': 33,
      'provider': 'SANDBOX',
      'status': 'ERROR',
      'last_synced_at': '2026-11-19T08:30:00',
    },
  ];

  @override
  Future<FinanceRecord> syncFeed(int id) async {
    saved = {'id': id};
    return {'fetched_lines': 2};
  }

  @override
  Future<List<FinanceRecord>> companies() async => [
    {'id': 44, 'name': 'Yönetim şirketi'},
  ];

  @override
  Future<FinanceRecord> companyOptions() async => {
    'users': [
      {'id': 'u-7', 'full_name': 'Ayşe Yılmaz', 'email': 'ayse@example.test'},
      {'id': 'u-8', 'full_name': 'Mehmet Kaya', 'email': 'mk@example.test'},
    ],
    'bound_site_ids': <String>[],
  };

  @override
  Future<void> addCompanyMember(int id, FinanceRecord body) async =>
      saved = {'id': id, ...body};

  List<FinanceRecord> members = [
    {
      'membership_id': 71,
      'user_ref': 'u-7',
      'full_name': 'Ayşe Yılmaz',
      'email': 'ayse@example.test',
    },
  ];

  @override
  Future<List<FinanceRecord>> companyMembers(int id) async => [...members];

  @override
  Future<void> removeCompanyMember(int id, int membershipId) async {
    members.removeWhere((m) => m['membership_id'] == membershipId);
    saved = {'id': id, 'removed': membershipId};
  }

  @override
  Future<void> detachCompanySite(int id, String siteId) async =>
      saved = {'id': id, 'site_id': siteId};

  @override
  Future<FinanceRecord> companySummary(int id) async => {
    'company': {'id': id, 'name': 'Yönetim şirketi'},
    'sites': <FinanceRecord>[
      {
        'site_id': '9',
        'site_name': 'Kardelen',
        'units': 4,
        'overdue_items': 5,
        'overdue_units': 2,
        'open_cases': 0,
        'open_receivables': '4500.00',
        'monthly_fee': '100.00',
        'vat_rate': '20',
      },
    ],
    'total_receivables': '0',
    'total_monthly_fees': '0',
  };

  @override
  Future<List<FinanceRecord>> feeInvoices(int id) async => invoices;
  List<FinanceRecord> invoices = [];

  @override
  Future<void> createCompany(FinanceRecord body) async =>
      throw const ApiException(
        message: 'A company with tax id 1234567890 exists',
        statusCode: 409,
        code: 'COMPANY_TAX_ID_EXISTS',
      );

  @override
  Future<List<FinanceRecord>> issueFeeInvoices(
    int id,
    FinanceRecord body,
  ) async {
    saved = {'id': id, ...body};
    return [
      {
        'site_id': '9',
        'net_amount': '5000.00',
        'vat_amount': '1000.00',
        'total_amount': '6000.00',
      },
    ];
  }

  @override
  Future<FinanceRecord> bankStatus() async => {'client_id_configured': false};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _key(String id) => find.byKey(Key(id));

Future<void> _open(
  WidgetTester tester,
  Future<void> Function(BuildContext) show,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => show(context),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String id) async {
  final target = _key(id);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String field, String value) async {
  final input = find.descendant(
    of: _key('finance_ops_$field'),
    matching: find.byType(EditableText),
  );
  await tester.ensureVisible(input);
  await tester.enterText(input, value);
}

Future<void> _selectUnit(WidgetTester tester) async {
  await _tap(tester, 'finance_ops_unit_id');
  await _tap(tester, 'finance_ops_unit_id_unit-1');
}

void main() {
  // covers: SC-11-03-03
  testWidgets('lease form submits an exact amount for the selected unit', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showLeases(context, repo));
    await _tap(tester, 'finance_ops_new_lease');
    await _selectUnit(tester);
    await _enter(tester, 'tenant_name', 'Kiracı');
    await _enter(tester, 'monthly_rent', '1.234,56');
    await _enter(tester, 'lease_start', '2026-01-15');
    await _tap(tester, 'finance_ops_save');
    expect(repo.saved, {
      'unit_id': 'unit-1',
      'tenant_name': 'Kiracı',
      'monthly_rent': '1234.56',
      'lease_start': '2026-01-15',
    });
  });

  // covers: SC-07-18-21
  testWidgets('a read-only heating split offers no change', (tester) async {
    final repo = _FinanceRepository();
    await _open(
      tester,
      (context) => showHeatPeriods(context, repo, readOnly: true),
    );
    expect(find.byKey(const Key('finance_ops_new_heat')), findsNothing);
    await _tap(tester, 'finance_ops_heat_11');
    expect(find.byKey(const Key('finance_ops_heat_reading')), findsNothing);
    expect(find.byKey(const Key('finance_ops_heat_approve')), findsNothing);
  });

  // covers: SC-11-11-12
  testWidgets('the readings table saves several units and skips blank rows', (
    tester,
  ) async {
    final repo = _FinanceRepository()
      ..unitRows = [
        {'id': 'unit-1', 'label': 'A Blok 1'},
        {'id': 'unit-2', 'label': 'A Blok 2'},
        {'id': 'unit-3', 'label': 'A Blok 3'},
      ];
    await _open(tester, (context) => showHeatPeriods(context, repo));
    await _tap(tester, 'finance_ops_heat_11');
    await _tap(tester, 'finance_ops_heat_readings_table');
    Future<void> enter(String key, String value) async {
      final field = find.byKey(Key(key));
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
      await tester.pump();
    }

    await enter('heat_previous_unit-1', '999999999999999999999999999999');
    await enter('heat_current_unit-1', '1,1234');
    await enter('heat_weight_unit-1', '2147483648');
    await _tap(tester, 'heat_readings_save');
    expect(repo.saved, isNull);
    expect(find.text('Geçerli bir önceki endeks girin.'), findsOneWidget);
    expect(find.text('Geçerli bir güncel endeks girin.'), findsOneWidget);
    expect(find.text('Geçerli bir alan ağırlığı girin.'), findsOneWidget);
    await enter('heat_weight_unit-1', '');
    await enter('heat_previous_unit-1', '1,123');
    await enter('heat_current_unit-1', '1,456');
    await enter('heat_previous_unit-2', '200');
    await enter('heat_current_unit-2', '100');
    await _tap(tester, 'heat_readings_save');
    expect(repo.saved, isNull);
    expect(
      find.text('Güncel endeks önceki endeksten küçük olamaz.'),
      findsOneWidget,
    );
    await enter('heat_current_unit-2', '250');
    await _tap(tester, 'heat_readings_save');
    expect(repo.saved, {
      'id': 11,
      'readings': [
        {
          'unit_id': 'unit-1',
          'previous_reading': '1.123',
          'current_reading': '1.456',
        },
        {
          'unit_id': 'unit-2',
          'previous_reading': '200',
          'current_reading': '250',
        },
      ],
    });
  });

  testWidgets(
    'existing readings are prefilled and only edited rows are saved',
    (tester) async {
      final repo = _FinanceRepository()
        ..unitRows = [
          {'id': 'unit-1', 'label': 'A Blok 1'},
          {'id': 'unit-2', 'label': 'A Blok 2'},
        ]
        ..heatReadings = [
          {
            'unit_id': 'unit-1',
            'previous_reading': '10',
            'current_reading': '20',
            'area_weight': 100,
          },
          {
            'unit_id': 'unit-2',
            'previous_reading': '30',
            'current_reading': '40',
            'area_weight': 200,
          },
        ];
      await _open(tester, (context) => showHeatPeriods(context, repo));
      await _tap(tester, 'finance_ops_heat_11');
      await _tap(tester, 'finance_ops_heat_readings_table');
      final field = find.byKey(const Key('heat_current_unit-1'));
      expect(tester.widget<TextFormField>(field).controller!.text, '20');
      await tester.enterText(field, '25');
      await _tap(tester, 'heat_readings_save');
      expect(repo.saved, {
        'id': 11,
        'readings': [
          {
            'unit_id': 'unit-1',
            'previous_reading': '10',
            'current_reading': '25',
            'area_weight': 100,
          },
        ],
      });
    },
  );

  // covers: SC-11-11-12
  testWidgets(
    'the previous index comes from the last period and the equal key hides area weight',
    (tester) async {
      final repo = _FinanceRepository()
        ..heatPeriodRows = [
          {
            'id': 10,
            'label': 'Kasım dönemi',
            'period_start': '2025-11-01',
            'period_end': '2025-11-30',
            'status': 'APPROVED',
          },
          {
            'id': 11,
            'label': 'Aralık dönemi',
            'period_start': '2025-12-01',
            'period_end': '2025-12-31',
            'status': 'DRAFT',
            'allocation_key': 'EQUAL',
          },
        ]
        ..heatDetails = {
          10: {
            'id': 10,
            'status': 'APPROVED',
            'shares': <FinanceRecord>[],
            'readings': [
              {'unit_id': 'unit-1', 'current_reading': '120'},
            ],
          },
          11: {
            'id': 11,
            'status': 'DRAFT',
            'allocation_key': 'EQUAL',
            'total_cost': '100.00',
            'due_date': '2026-02-01',
            'shares': <FinanceRecord>[],
            'readings': <FinanceRecord>[],
          },
        };
      await _open(tester, (context) => showHeatPeriods(context, repo));
      await _tap(tester, 'finance_ops_heat_11');
      await _tap(tester, 'finance_ops_heat_readings_table');
      final previous = find.byKey(const Key('heat_previous_unit-1'));
      expect(tester.widget<TextFormField>(previous).controller!.text, '120');
      expect(find.byKey(const Key('heat_weight_unit-1')), findsNothing);

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await _tap(tester, 'finance_ops_heat_reading');
      expect(find.byKey(const Key('finance_ops_area_weight')), findsNothing);
      await _selectUnit(tester);
      final single = find.descendant(
        of: _key('finance_ops_previous_reading'),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(single).controller.text, '120');
    },
  );

  testWidgets('a batch error warns that earlier readings may have saved', (
    tester,
  ) async {
    final repo = _FinanceRepository()..failHeatSave = true;
    await _open(tester, (context) => showHeatPeriods(context, repo));
    await _tap(tester, 'finance_ops_heat_11');
    await _tap(tester, 'finance_ops_heat_readings_table');
    await tester.enterText(find.byKey(const Key('heat_previous_unit-1')), '1');
    await tester.enterText(find.byKey(const Key('heat_current_unit-1')), '2');
    await _tap(tester, 'heat_readings_save');
    expect(
      find.textContaining('Önceki satırlar kaydedilmiş olabilir'),
      findsOneWidget,
    );
  });

  // covers: SC-11-11-02
  testWidgets('heat readings preserve fractional precision', (tester) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showHeatPeriods(context, repo));
    await _tap(tester, 'finance_ops_heat_11');
    await _tap(tester, 'finance_ops_heat_reading');
    await _selectUnit(tester);
    await _enter(tester, 'previous_reading', '1,123');
    await _enter(tester, 'current_reading', '1,456');
    await _tap(tester, 'finance_ops_save');
    expect(repo.saved, {
      'id': 11,
      'readings': [
        {
          'unit_id': 'unit-1',
          'previous_reading': '1.123',
          'current_reading': '1.456',
        },
      ],
    });
  });

  // covers: SC-11-11-06
  testWidgets(
    'a current reading below the previous one is named on the field',
    (tester) async {
      final repo = _FinanceRepository();
      await _open(tester, (context) => showHeatPeriods(context, repo));
      await _tap(tester, 'finance_ops_heat_11');
      await _tap(tester, 'finance_ops_heat_reading');
      await _selectUnit(tester);
      await _enter(tester, 'previous_reading', '200');
      await _enter(tester, 'current_reading', '100');
      await _tap(tester, 'finance_ops_save');
      expect(
        find.text('Güncel endeks önceki endeksten küçük olamaz.'),
        findsOneWidget,
      );
      expect(repo.saved, isNull);
    },
  );

  // covers: SC-11-11-07
  testWidgets('approval waits for every reading, then lists the charges', (
    tester,
  ) async {
    FinanceRecord share(String unit, bool missing) => {
      'unit_id': unit,
      'unit_label': unit,
      'fixed_amount': '2.00',
      'consumption_amount': '3.00',
      'total_amount': '5.00',
      'reading_missing': missing,
    };
    final repo = _FinanceRepository()
      ..heatShares = [share('A Blok D:1', false), share('A Blok D:2', true)];
    await _open(tester, (context) => showHeatPeriods(context, repo));
    await _tap(tester, 'finance_ops_heat_11');

    expect(
      find.text('Onay için okuması eksik daireler: A Blok D:2'),
      findsOneWidget,
    );
    expect(find.textContaining('Okuma bekliyor'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('finance_ops_heat_approve')),
          )
          .onPressed,
      isNull,
    );

    repo.heatShares = [share('A Blok D:1', false), share('A Blok D:2', false)];
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    await _tap(tester, 'finance_ops_heat_11');
    await _tap(tester, 'finance_ops_heat_approve');
    expect(find.text('Son ödeme günü · 01.02.2026'), findsOneWidget);
    expect(find.text('A Blok D:2'), findsWidgets);
  });

  // covers: SC-11-11-10
  testWidgets(
    'heating approval titles the action once and tucks law behind Mevzuat',
    (tester) async {
      final repo = _FinanceRepository()
        ..heatShares = [
          {
            'unit_id': 'unit-1',
            'unit_label': 'A Blok D:1',
            'fixed_amount': '2.00',
            'consumption_amount': '3.00',
            'total_amount': '5.00',
            'reading_missing': false,
          },
        ]
        ..heatDetails[11] = {
          'id': 11,
          'status': 'DRAFT',
          'total_cost': '10.99',
          'due_date': '2026-02-01',
          'legal_note': 'Yönetmelik metni',
          'shares': [
            {
              'unit_id': 'unit-1',
              'unit_label': 'A Blok D:1',
              'fixed_amount': '2.00',
              'consumption_amount': '3.00',
              'total_amount': '5.00',
              'reading_missing': false,
            },
          ],
          'readings': <Object?>[],
        };
      await _open(tester, (context) => showHeatPeriods(context, repo));
      await _tap(tester, 'finance_ops_heat_11');
      expect(
        find.textContaining('Tüketim payı sayaç okumalarına'),
        findsOneWidget,
      );
      expect(find.text('Yönetmelik metni'), findsNothing);
      await tester.tap(find.text('Mevzuat'));
      await tester.pumpAndSettle();
      expect(find.text('Yönetmelik metni'), findsOneWidget);
      await _tap(tester, 'finance_ops_heat_approve');
      expect(find.text('Isınma gideri onayı'), findsOneWidget);
      expect(find.text('Isınma giderini tahakkuk ettir'), findsNothing);
      expect(find.text('Tahakkuk ettir (₺10,99)'), findsOneWidget);
    },
  );

  // covers: SC-11-11-05
  testWidgets('heating form rejects a share above 100 and previews the split', (
    tester,
  ) async {
    final repo = _FinanceRepository()..floorArea = '80.00';
    await _open(tester, (context) => showHeatPeriods(context, repo));
    await _tap(tester, 'finance_ops_new_heat');
    await _enter(tester, 'total_cost', '1000,00');
    await _enter(tester, 'consumption_share_percent', '150');
    await _tap(tester, 'finance_ops_save');
    expect(find.text('0 ile 100 arasında bir değer girin.'), findsOneWidget);
    await _enter(tester, 'consumption_share_percent', '60');
    await tester.pumpAndSettle();
    expect(
      find.text('Toplam ₺1.000,00 = Tüketim ₺600,00 + Sabit ₺400,00'),
      findsOneWidget,
    );
    expect(_key('finance_ops_cancel'), findsOneWidget);
    expect(_key('finance_ops_period_start_calendar'), findsOneWidget);
    // The per-unit split from the server follows after a typing pause.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(_key('finance_ops_preview_unit-1'), findsOneWidget);
    expect(find.text('Daire payları toplamı ₺1.000,00'), findsOneWidget);
  });

  // covers: SC-11-11-93
  testWidgets('heating form names flats without m² instead of previewing', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showHeatPeriods(context, repo));
    await _tap(tester, 'finance_ops_new_heat');
    await _enter(tester, 'total_cost', '1000,00');
    await tester.pumpAndSettle();
    // The per-unit split follows after a typing pause.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(_key('finance_ops_preview_missing_areas'), findsOneWidget);
    expect(_key('finance_ops_preview_unit-1'), findsNothing);

    // Typing again shows the split again without reading the areas again.
    await _enter(tester, 'total_cost', '2000,00');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(_key('finance_ops_preview_missing_areas'), findsOneWidget);
    expect(repo.floorAreaReads, 1);
  });

  // covers: SC-11-11-05
  testWidgets('unit floor area is saved as a decimal', (tester) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showHeatPeriods(context, repo));
    await _tap(tester, 'finance_ops_heat_areas');
    await _tap(tester, 'finance_ops_area_unit-1');
    await _enter(tester, 'floor_area_m2', '87,5');
    await _tap(tester, 'finance_ops_save');
    expect(repo.saved, {'unit_id': 'unit-1', 'floor_area_m2': '87.5'});
  });

  testWidgets('meeting rejects invalid local dates and missing times', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showMeetings(context, repo));
    await _tap(tester, 'finance_ops_new_meeting');
    await _enter(tester, 'location', 'Hall');
    await _enter(tester, 'agenda_titles', 'Budget');
    for (final value in [
      '2026-02-30 10:00',
      '2026-02-28',
      '2026-02-28 25:00',
    ]) {
      await _enter(tester, 'scheduled_at', value);
      await _tap(tester, 'finance_ops_save');
      expect(find.text('Geçerli bir değer girin.'), findsOneWidget);
      expect(repo.saved, isNull);
      expect(_key('finance_ops_scheduled_at'), findsOneWidget);
    }
    // covers: SC-07-26-20
    await _enter(tester, 'scheduled_at', '28.02.2026 10:00');
    await _tap(tester, 'finance_ops_save');
    expect(
      repo.saved?['scheduled_at'],
      DateTime(2026, 2, 28, 10).toUtc().toIso8601String(),
    );
  });

  // covers: SC-11-12-25
  testWidgets('assembly vote uses the selected attendee and agenda item', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showMeetings(context, repo));
    await _tap(tester, 'finance_ops_meeting_22');
    expect(find.text('Toplantı yeter sayısı sağlandı'), findsOneWidget);
    await _tap(tester, 'finance_ops_vote_23');
    await _selectUnit(tester);
    await _tap(tester, 'finance_ops_vote');
    await _tap(tester, 'finance_ops_vote_YES');
    await _tap(tester, 'finance_ops_save');
    expect(repo.saved, {
      'id': 23,
      'votes': [
        {'unit_id': 'unit-1', 'vote': 'YES'},
      ],
    });
  });

  // covers: SC-11-09-03
  // covers: SC-11-13-04
  testWidgets('bank feed rows show Turkish state and date', (tester) async {
    await _open(
      tester,
      (context) => showBankFeeds(context, _FinanceRepository()),
    );

    expect(find.text('Test ortamı'), findsOneWidget);
    expect(
      find.textContaining('Hata · Son eşitleme: 19.11.2026 08:30'),
      findsOneWidget,
    );
    expect(find.textContaining('ERROR'), findsNothing);
  });

  testWidgets('bank sync submits the selected feed', (tester) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showBankFeeds(context, repo));
    await _tap(tester, 'finance_ops_sync_33');
    await _tap(tester, 'finance_ops_save');
    expect(repo.saved, {'id': 33});
  });

  // covers: SC-11-13-02, SC-11-13-93
  testWidgets('company console previews the month before issuing fees', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showCompanies(context, repo, const []));
    await _tap(tester, 'finance_ops_company_44');
    await _tap(tester, 'finance_ops_issue_fees');
    final now = DateTime.now();
    final month = DateTime(
      now.year,
      now.month,
    ).toIso8601String().substring(0, 7);
    await _tap(tester, 'finance_ops_period');
    await _tap(tester, 'finance_ops_period_$month');
    await _tap(tester, 'finance_ops_save');
    expect(repo.saved, {'id': 44, 'period': month, 'preview': true});
    expect(find.textContaining('Dönem: '), findsOneWidget);
    expect(find.textContaining('Genel toplam: ₺6.000,00'), findsOneWidget);

    await _tap(tester, 'btn_confirm_ok');
    expect(repo.saved, {'id': 44, 'period': month});
    expect(find.text('1 fatura kesildi.'), findsOneWidget);
  });

  // covers: SC-11-13-99
  testWidgets('portfolio site row labels open receivables and flats owing', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showCompanies(context, repo, const []));
    await _tap(tester, 'finance_ops_company_44');
    expect(find.text('Açık alacak: ₺4.500,00'), findsOneWidget);
    expect(find.textContaining('2 gecikmiş daire'), findsOneWidget);
  });

  // covers: SC-11-13-90
  testWidgets('a service invoice reads in Turkish and opens with its split', (
    tester,
  ) async {
    final repo = _FinanceRepository()
      ..invoices = [
        {
          'id': 5,
          'site_id': '9',
          'period': '2026-11',
          'net_amount': '1000.50',
          'vat_amount': '200.10',
          'total_amount': '1200.60',
          'document_type': 'E_ARSIV',
          'status': 'ISSUED',
          'integrator_uuid': 'ettn-5',
          'issued_at': '2026-12-31T21:20:00Z',
        },
      ];
    await _open(tester, (context) => showCompanies(context, repo, const []));
    await _tap(tester, 'finance_ops_company_44');
    expect(find.text('e-Arşiv · Kesildi'), findsOneWidget);
    final row = find.byKey(const ValueKey('finance_ops_invoice_5'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.textContaining('ettn-5'), findsOneWidget);
    expect(find.textContaining('Düzenleme tarihi: 01.01.2027'), findsOneWidget);
    expect(find.textContaining('Matrah: ₺1.000,50'), findsOneWidget);
  });

  // covers: SC-11-11-92
  testWidgets('the heating period accepts a date typed the Turkish way', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showHeatPeriods(context, repo));
    await _tap(tester, 'finance_ops_new_heat');
    await _enter(tester, 'period_start', '01/10');
    await _tap(tester, 'finance_ops_save');
    expect(find.text('Geçerli bir tarih girin (GG.AA.YYYY).'), findsOneWidget);

    await _enter(tester, 'period_start', '01.10.2026');
    await _tap(tester, 'finance_ops_save');
    expect(find.text('Geçerli bir tarih girin (GG.AA.YYYY).'), findsNothing);
    expect(find.text('Biçim: GG.AA.YYYY'), findsWidgets);
  });

  testWidgets('company form checks the tax id before calling the server', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showCompanies(context, repo, const []));
    await _tap(tester, 'finance_ops_create_company');
    expect(find.text('10/11 hane'), findsOneWidget);
    for (final entry in {
      'abc': 'Vergi numarası yalnızca rakam içermelidir.',
      '12345': 'Vergi numarası 10 (VKN) veya 11 (TCKN) haneli olmalıdır.',
      '9042187365': 'Vergi numarası geçerli değil.',
    }.entries) {
      await _enter(tester, 'tax_id', entry.key);
      await _tap(tester, 'finance_ops_save');
      expect(find.text(entry.value), findsOneWidget);
    }
    expect(validateTaxId('0010180009'), isNull);
    expect(validateTaxId('10000000146'), isNull);
    expect(
      AppStrings.localizeBackendMessage(
        'the check digits of the tax id do not match',
      ),
      'Vergi numarasının kontrol hanesi hatalı.',
    );
  });

  testWidgets('a member is found by search and the field error clears', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showCompanies(context, repo, const []));
    await _tap(tester, 'finance_ops_company_44');
    await _tap(tester, 'finance_ops_add_member');
    await _tap(tester, 'finance_ops_save');
    expect(find.text('Bir seçenek seçin.'), findsOneWidget);
    await _tap(tester, 'finance_ops_user_ref');
    await tester.enterText(_key('field_sp_selection_search'), 'mehmet');
    await tester.pumpAndSettle();
    expect(find.text('Ayşe Yılmaz'), findsNothing);
    await _tap(tester, 'finance_ops_user_ref_u-8');
    expect(find.text('Bir seçenek seçin.'), findsNothing);
    await _tap(tester, 'finance_ops_save');
    expect(repo.saved, {'id': 44, 'user_ref': 'u-8'});
  });

  testWidgets('company URL opens the console and unbinding is confirmed', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    final view = ValueNotifier<String?>('companies/44');
    addTearDown(view.dispose);
    await _open(
      tester,
      (context) => showCompanies(context, repo, const [], view: view),
    );
    expect(find.text('Toplam açık alacak'), findsOneWidget);
    expect(find.text('Bağımsız bölüm'), findsOneWidget);
    expect(find.textContaining('Bu ay tahsilat —'), findsOneWidget);
    await _tap(tester, 'finance_ops_site_9');
    await _tap(tester, 'finance_ops_detach_site');
    expect(repo.saved, isNull);
    await _tap(tester, 'btn_confirm_detach_site');
    expect(repo.saved, {'id': 44, 'site_id': '9'});
    Navigator.pop(tester.element(_key('finance_ops_edit_company')));
    await tester.pumpAndSettle();
    expect(view.value, 'companies');
    expect(
      AppRoutes.adminView(Uri.parse('/admin/companies/44')),
      'companies/44',
    );
  });

  // covers: SC-11-13-91
  testWidgets('a duplicate tax number is marked on its field', (tester) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showCompanies(context, repo, const []));
    await _tap(tester, 'finance_ops_create_company');
    await _enter(tester, 'name', 'Yeni Yönetim');
    await _enter(tester, 'tax_id', '1234567890');
    await _enter(tester, 'tax_office', 'Kadıköy');
    await _tap(tester, 'finance_ops_save');
    expect(
      find.descendant(
        of: _key('finance_ops_tax_id'),
        matching: find.text('Bu vergi numarasıyla kayıtlı bir şirket var.'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a refusal toast leaves with the form that raised it', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showCompanies(context, repo, const []));
    await _tap(tester, 'finance_ops_create_company');
    await _enter(tester, 'name', 'Yeni Yönetim');
    await _enter(tester, 'tax_id', '1234567890');
    await _enter(tester, 'tax_office', 'Kadıköy');
    await _tap(tester, 'finance_ops_save');
    expect(find.byType(SnackBar), findsOneWidget);
    await _tap(tester, 'finance_ops_cancel');
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('the bank screen says whether the connection is configured', (
    tester,
  ) async {
    await _open(
      tester,
      (context) => showBankConfiguration(context, _FinanceRepository()),
    );
    expect(find.textContaining('yapılandırılmadı'), findsOneWidget);
    expect(
      AppStrings.localizeBackendMessage(
        'Client ID and Client Secret are required to test connection with Kuveyt Türk Sandbox.',
      ),
      contains('henüz yapılandırılmadı'),
    );
  });

  // covers: SC-11-13-92
  testWidgets('an invoiced company says why it cannot be deleted', (
    tester,
  ) async {
    final repo = _FinanceRepository()
      ..invoices = [
        {
          'id': 5,
          'site_id': '9',
          'period': '2026-11',
          'total_amount': '1200.60',
          'status': 'ISSUED',
        },
      ];
    await _open(tester, (context) => showCompanies(context, repo, const []));
    await _tap(tester, 'finance_ops_company_44');
    expect(
      find.text('Hizmet faturası kesilmiş bir şirket silinemez.'),
      findsOneWidget,
    );
    final delete = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('finance_ops_delete_company')),
    );
    expect(delete.onPressed, isNull);
  });

  // covers: SC-11-13-98
  testWidgets('members are listed and an addition is confirmed', (
    tester,
  ) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showCompanies(context, repo, const []));
    await _tap(tester, 'finance_ops_company_44');
    expect(find.text('Üyeler'), findsOneWidget);
    expect(find.text('ayse@example.test'), findsOneWidget);
    await _tap(tester, 'finance_ops_add_member');
    await _tap(tester, 'finance_ops_user_ref');
    // Someone who is already a member is not offered again.
    expect(_key('finance_ops_user_ref_u-7'), findsNothing);
    await _tap(tester, 'finance_ops_user_ref_u-8');
    await _tap(tester, 'finance_ops_save');
    expect(repo.saved, {'id': 44, 'user_ref': 'u-8'});
    expect(find.text('Üye eklendi.'), findsOneWidget);
  });

  // covers: SC-11-13-94
  testWidgets('a member is removed only after confirmation', (tester) async {
    final repo = _FinanceRepository();
    await _open(tester, (context) => showCompanies(context, repo, const []));
    await _tap(tester, 'finance_ops_company_44');
    await _tap(tester, 'finance_ops_remove_member_71');
    expect(repo.saved, isNull);
    await _tap(tester, 'btn_confirm_remove_member');
    expect(repo.saved, {'id': 44, 'removed': 71});
    expect(find.text('Üye çıkarıldı.'), findsOneWidget);
    expect(find.text('Şirkette üye yok'), findsOneWidget);
  });
}
