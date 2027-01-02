@Tags(['finance'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/ui/features/dues_governance/view_models/accrual_corrections_view_model.dart';
import 'package:sitepulse/ui/features/dues_governance/view_models/accrual_settings_view_model.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_accrual_correction_repository.dart';
import 'package:sitepulse_data/data/repositories/api_accrual_settings_repository.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/accrual_schedule.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_settings_repository.dart';

http.Response _jsonResponse(Object body, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(json.encode(body)),
      status,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

class _FakeAccrualSettingsRepository implements AccrualSettingsRepository {
  bool proration = false;
  AccrualSchedule schedule = const AccrualSchedule.defaults();
  Object? loadError;

  @override
  Future<bool> prorationPolicy({String? siteId}) async {
    if (loadError != null) throw loadError!;
    return proration;
  }

  @override
  Future<bool> setProrationPolicy(bool enabled, {String? siteId}) async {
    proration = enabled;
    return proration;
  }

  @override
  Future<AccrualSchedule> accrualSchedule() async {
    if (loadError != null) throw loadError!;
    return schedule;
  }

  @override
  Future<AccrualSchedule> updateAccrualSchedule(AccrualSchedule next) async {
    schedule = next;
    return schedule;
  }
}

class _FakeAccrualCorrectionRepository implements AccrualCorrectionRepository {
  List<AccrualCorrection> items = [
    AccrualCorrection(
      id: 1,
      siteId: 's1',
      unitId: 'u1',
      dueId: 'due-1',
      period: '2026-10',
      debtorType: 'OWNER',
      kind: 'CREDIT_NOTE',
      amount: Decimal.parse('100.00'),
      reason: 'Yanlış tarife farkı',
      requestedBy: 'manager-1',
      status: 'PENDING',
    ),
    AccrualCorrection(
      id: 2,
      siteId: 's1',
      unitId: 'u2',
      dueId: 'due-2',
      period: '2026-09',
      debtorType: 'TENANT',
      kind: 'RESPONSIBILITY_TRANSFER',
      amount: Decimal.parse('500.00'),
      reason: 'Kiracı çıkışı sorumluluk devri',
      requestedBy: 'manager-1',
      status: 'APPROVED',
      decidedBy: 'manager-2',
      replacementShares: [
        CorrectionReplacementShare(
          debtorType: 'TENANT',
          amount: Decimal.parse('300.00'),
        ),
        CorrectionReplacementShare(
          debtorType: 'OWNER',
          amount: Decimal.parse('200.00'),
        ),
      ],
    ),
  ];

  @override
  Future<List<AccrualCorrection>> listCorrections() async => items;

  @override
  Future<AccrualCorrection> requestCorrection(
    RequestAccrualCorrectionInput input,
  ) async {
    final created = AccrualCorrection(
      id: items.length + 1,
      siteId: 's1',
      unitId: 'u1',
      dueId: input.dueId,
      period: '2026-11',
      debtorType: 'OWNER',
      kind: input.kind.apiValue,
      amount: input.amount ?? Decimal.parse('500.00'),
      reason: input.reason,
      requestedBy: 'manager-1',
      status: 'PENDING',
      replacementShares: input.replacementShares,
    );
    items = [created, ...items];
    return created;
  }

  @override
  Future<AccrualCorrection> decideCorrection(
    int id, {
    required bool approve,
    String? note,
  }) async {
    final current = items.firstWhere((e) => e.id == id);
    final updated = AccrualCorrection(
      id: current.id,
      siteId: current.siteId,
      unitId: current.unitId,
      dueId: current.dueId,
      period: current.period,
      debtorType: current.debtorType,
      kind: current.kind,
      amount: current.amount,
      reason: current.reason,
      requestedBy: current.requestedBy,
      status: approve ? 'APPROVED' : 'REJECTED',
      decidedBy: 'manager-2',
      decisionNote: note,
      replacementShares: current.replacementShares,
    );
    items = [for (final item in items) item.id == id ? updated : item];
    return updated;
  }

  @override
  Future<BulkTariffCorrectionResult> requestBulkTariffCorrection(
    String periodId,
    BulkTariffCorrectionInput input,
  ) async {
    final created = AccrualCorrection(
      id: items.length + 1,
      siteId: 's1',
      unitId: 'u3',
      dueId: 'due-3',
      period: periodId,
      debtorType: 'OWNER',
      kind: 'CREDIT_NOTE',
      amount: Decimal.parse('50.00'),
      reason: input.reason,
      requestedBy: 'manager-1',
      status: 'PENDING',
    );
    items = [created, ...items];
    return BulkTariffCorrectionResult(
      periodKey: '2026-10',
      createdCount: 1,
      skippedCount: 0,
      corrections: [created],
      skipped: const [],
    );
  }

  @override
  Future<List<DuesPeriodItem>> billingPeriods({String? siteId}) async => const [];

  @override
  Future<List<HouseTypeTariff>> houseTypes({String? siteId}) async => const [];

  @override
  Future<List<HomeOwnerItem>> units({String? siteId}) async => const [];

  @override
  Future<ResidentStatement> unitStatement(String unitId) async =>
      const ResidentStatement(
        unitId: 'u1',
        unitLabel: 'A Blok D:1',
        asOf: null,
        debtors: [],
        receipts: [],
      );
}

void main() {
  group('AccrualSchedule domain model', () {
    test('serializes and validates schedule boundaries', () {
      final schedule = AccrualSchedule(
        accrualDay: 5,
        dueDay: 20,
        graceDays: 3,
        catchUpLimitMonths: 24,
        goLiveDate: DateTime(2026, 1, 15),
      );
      expect(schedule.validate(), isNull);
      expect(schedule.toJson(), {
        'accrual_day': 5,
        'due_day': 20,
        'grace_days': 3,
        'catch_up_limit_months': 24,
        'go_live_date': '2026-01-15',
      });

      final roundTrip = AccrualSchedule.fromJson(schedule.toJson());
      expect(roundTrip, schedule);

      expect(schedule.copyWith(accrualDay: 29).validate(), isNotNull);
      expect(schedule.copyWith(dueDay: 0).validate(), isNotNull);
      expect(schedule.copyWith(graceDays: 31).validate(), isNotNull);
      expect(schedule.copyWith(catchUpLimitMonths: 61).validate(), isNotNull);
    });
  });

  group('API repositories', () {
    test('ApiAccrualSettingsRepository calls proration and accrual-schedule endpoints', () async {
      final requests = <String>[];
      final client = SitePulseApiClient(
        baseUrlOverride: 'https://api.example.com',
        transport: MockClient((request) async {
          requests.add('${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}');
          if (request.url.path == '/api/v1/site-admin/proration-policy') {
            if (request.method == 'GET') {
              return _jsonResponse({'site_id': 's1', 'proration_enabled': false});
            }
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            return _jsonResponse({
              'site_id': 's1',
              'proration_enabled': body['proration_enabled'],
            });
          }
          if (request.url.path == '/api/v1/accrual-schedule') {
            if (request.method == 'GET') {
              return _jsonResponse({
                'accrual_day': 1,
                'due_day': 15,
                'grace_days': 2,
                'catch_up_limit_months': 12,
                'go_live_date': null,
              });
            }
            return _jsonResponse(jsonDecode(request.body) as Map<String, dynamic>);
          }
          return _jsonResponse({}, 404);
        }),
      );
      final repo = ApiAccrualSettingsRepository(client: client);
      expect(await repo.prorationPolicy(siteId: 's1'), isFalse);
      expect(await repo.setProrationPolicy(true, siteId: 's1'), isTrue);

      final loaded = await repo.accrualSchedule();
      expect(loaded.graceDays, 2);

      final saved = await repo.updateAccrualSchedule(
        loaded.copyWith(accrualDay: 3, goLiveDate: () => DateTime(2026, 3, 1)),
      );
      expect(saved.accrualDay, 3);
      expect(saved.goLiveDate, DateTime(2026, 3, 1));
      expect(requests, [
        'GET /api/v1/site-admin/proration-policy?site_id=s1',
        'PUT /api/v1/site-admin/proration-policy?site_id=s1',
        'GET /api/v1/accrual-schedule',
        'PUT /api/v1/accrual-schedule',
      ]);
    });

    test('ApiAccrualCorrectionRepository calls correction and bulk tariff endpoints', () async {
      final requests = <String>[];
      final client = SitePulseApiClient(
        baseUrlOverride: 'https://api.example.com',
        transport: MockClient((request) async {
          requests.add('${request.method} ${request.url.path}');
          if (request.url.path == '/api/v1/accrual-corrections' &&
              request.method == 'GET') {
            return _jsonResponse([
              {
                'id': 11,
                'site_id': 's1',
                'unit_id': 'u1',
                'due_id': 'd1',
                'period': '2026-10',
                'debtor_type': 'OWNER',
                'kind': 'RESPONSIBILITY_TRANSFER',
                'amount': '450.25',
                'reason': 'Mülkiyet devri sonrası sorumluluk aktarımı',
                'requested_by': 'mgr-1',
                'requested_at': '2026-12-01T10:00:00Z',
                'status': 'PENDING',
                'replacement_shares': [
                  {'debtor_type': 'OWNER', 'amount': '225.25', 'liable_person_id': 10},
                  {'debtor_type': 'OWNER', 'amount': '225.00', 'liable_person_id': 11},
                ],
                'replacement_due_ids': [],
                'self_approved': false,
              },
            ]);
          }
          if (request.url.path == '/api/v1/accrual-corrections' &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            return _jsonResponse({
              'id': 12,
              'site_id': 's1',
              'unit_id': 'u1',
              'due_id': body['due_id'],
              'period': '2026-10',
              'debtor_type': 'OWNER',
              'kind': body['kind'],
              'amount': body['amount'] ?? '450.25',
              'reason': body['reason'],
              'requested_by': 'mgr-1',
              'requested_at': '2026-12-01T10:05:00Z',
              'status': 'PENDING',
              'replacement_shares': body['replacement_shares'] ?? [],
              'replacement_due_ids': [],
            }, 201);
          }
          if (request.url.path == '/api/v1/accrual-corrections/12/decide') {
            return _jsonResponse({
              'id': 12,
              'site_id': 's1',
              'unit_id': 'u1',
              'due_id': 'd1',
              'period': '2026-10',
              'debtor_type': 'OWNER',
              'kind': 'CREDIT_NOTE',
              'amount': '50.00',
              'reason': 'Test credit note',
              'requested_by': 'mgr-1',
              'requested_at': '2026-12-01T10:05:00Z',
              'status': 'APPROVED',
              'decided_by': 'mgr-2',
              'decided_at': '2026-12-01T10:06:00Z',
              'principal_before': '500.00',
              'penalty_reversed': '2.50',
              'advance_credited': '0.00',
              'replacement_shares': [],
              'replacement_due_ids': [],
              'self_approved': false,
            });
          }
          if (request.url.path ==
              '/api/v1/billing-periods/p-10/bulk-tariff-correction') {
            return _jsonResponse({
              'period_key': '2026-10',
              'created_count': 2,
              'skipped_count': 1,
              'corrections': [],
              'skipped': [
                {
                  'due_id': 'd-paid',
                  'unit_label': 'A Blok D:16',
                  'reason':
                      'Borç tamamen ödendi. Tutarı değiştirmek için ödemeyi geri alın veya açık ayda ek borç oluşturun.',
                },
              ],
            }, 201);
          }
          return _jsonResponse({}, 404);
        }),
      );
      final repo = ApiAccrualCorrectionRepository(client: client);
      final list = await repo.listCorrections();
      expect(list.single.amount, Decimal.parse('450.25'));
      expect(list.single.replacementShares.length, 2);

      final created = await repo.requestCorrection(
        RequestAccrualCorrectionInput(
          dueId: 'd1',
          kind: AccrualCorrectionKind.creditNote,
          amount: Decimal.parse('50.00'),
          reason: 'Tarife düzeltmesi',
        ),
      );
      expect(created.id, 12);

      final approved = await repo.decideCorrection(12, approve: true);
      expect(approved.isApproved, isTrue);
      expect(approved.penaltyReversed, Decimal.parse('2.50'));

      final bulk = await repo.requestBulkTariffCorrection(
        'p-10',
        BulkTariffCorrectionInput(
          houseType: '3+1',
          newAmount: Decimal.parse('1200.00'),
          reason: 'Genel kurul kararıyla 3+1 tarife düzeltmesi',
        ),
      );
      expect(bulk.createdCount, 2);
      expect(bulk.skippedCount, 1);
      expect(bulk.skipped.single.dueId, 'd-paid');
      expect(bulk.skipped.single.unitLabel, 'A Blok D:16');
      expect(bulk.skipped.single.reason, contains('Borç tamamen ödendi'));
      expect(requests, [
        'GET /api/v1/accrual-corrections',
        'POST /api/v1/accrual-corrections',
        'POST /api/v1/accrual-corrections/12/decide',
        'POST /api/v1/billing-periods/p-10/bulk-tariff-correction',
      ]);
    });
  });

  group('ViewModels', () {
    test('AccrualSettingsViewModel loads and saves proration and schedule', () async {
      final repo = _FakeAccrualSettingsRepository();
      final vm = AccrualSettingsViewModel(repository: repo, siteId: 's1');
      await vm.load();
      expect(vm.prorationEnabled, isFalse);
      expect(vm.hasScheduleChanges, isFalse);

      await vm.setProrationEnabled(true);
      expect(vm.prorationEnabled, isTrue);

      vm.updateDraft(vm.draftSchedule.copyWith(accrualDay: 4, graceDays: 5));
      expect(vm.hasScheduleChanges, isTrue);

      await vm.saveSchedule();
      expect(vm.hasScheduleChanges, isFalse);
      expect(vm.schedule.accrualDay, 4);
      expect(vm.schedule.graceDays, 5);
    });

    test('AccrualCorrectionsViewModel filters, requests, decides, and runs bulk correction', () async {
      final repo = _FakeAccrualCorrectionRepository();
      final vm = AccrualCorrectionsViewModel(repository: repo, siteId: 's1');
      await vm.load();
      expect(vm.totalCount, 2);
      expect(vm.pendingCount, 1);
      expect(vm.approvedCount, 1);

      vm.setStatusFilter('PENDING');
      expect(vm.filteredCorrections.map((c) => c.id), [1]);

      vm.setStatusFilter('ALL');
      vm.setKindFilter('RESPONSIBILITY_TRANSFER');
      expect(vm.filteredCorrections.map((c) => c.id), [2]);

      vm.setKindFilter(null);
      await vm.decideCorrection(1, approve: true);
      expect(vm.pendingCount, 0);
      expect(vm.approvedCount, 2);

      final bulk = await vm.requestBulkTariffCorrection(
        'p-10',
        const BulkTariffCorrectionInput(reason: 'Toplu tarife güncellemesi'),
      );
      expect(bulk.createdCount, 1);
      expect(vm.pendingCount, 1);
    });
  });
}
