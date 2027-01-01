@Tags(['finance', 'ui'])
library;

import 'dart:async';

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_payments_phase3_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/payments/payment_reassignment_page.dart';
import 'package:sitepulse/ui/payments/finance_hub_page.dart';
import 'package:sitepulse/ui/components/step_up_prompt.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payment_reassignment_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

HomeOwnerItem _unit(String id, {String? tenant}) => HomeOwnerItem(
  unitId: id,
  siteId: 'site-1',
  block: 'A',
  unitNo: int.parse(id),
  floor: 1,
  ownerFullName: 'Owner $id',
  tenantFullName: tenant,
  email: '',
  phone: '',
  occupancyStatus: 'VACANT',
  landShare: '1/10',
  monthlyDues: Decimal.parse('100.00'),
  houseType: '2+1',
  isResident: false,
  mustChangePassword: false,
  createdAt: DateTime(2026),
);

PaymentReassignment _pending({bool canApprove = true}) => PaymentReassignment(
  id: 'PRG-1',
  siteId: 'site-1',
  originalReceiptNumber: 'TAH-1',
  originalUnitId: '1',
  targetUnitId: '2',
  targetPayerRole: 'OWNER',
  targetPayerName: 'Owner 2',
  amount: Decimal.parse('123.45'),
  reason: 'Wrong flat',
  status: 'PENDING',
  requestedBy: 'manager-1',
  callerCanApprove: canApprove,
);

class _Residents extends Fake implements ResidentsRepository {
  final bool tenant;
  _Residents({this.tenant = false});
  @override
  Future<List<HomeOwnerItem>> homeOwners(String siteId) async {
    expect(siteId, 'site-1');
    return [
      _unit('1'),
      _unit('2', tenant: tenant ? 'Tenant 2' : null),
      _unit('3'),
    ];
  }
}

class _Statements extends Fake implements AccrualCorrectionRepository {
  _Statements({this.ready});

  final Future<void>? ready;

  @override
  Future<ResidentStatement> unitStatement(String unitId) async {
    await ready;
    return ResidentStatement.fromJson({
      'unit_id': unitId,
      'debtors': [
        {'debtor_type': 'OWNER', 'total_outstanding': '0.00'},
        {'debtor_type': 'TENANT', 'total_outstanding': '1522.50'},
      ],
    });
  }
}

PaymentReassignmentPreview _preview() => PaymentReassignmentPreview.fromJson({
  'items': [
    {
      'due_id': 'due-1',
      'period': '2026-09',
      'expense_type': 'OPERATIONAL_DUES',
      'debtor_type': 'OWNER',
      'applied_principal': '100.01',
      'applied_penalty': '0.09',
      'remaining': '25.45',
    },
    {
      'due_id': 'due-2',
      'period': '2026-10',
      'expense_type': 'CAPITAL_DUES',
      'debtor_type': 'OWNER',
      'applied_principal': '0.00',
      'applied_penalty': '0.00',
      'remaining': '12.00',
    },
  ],
  'advance': '23.35',
  'excess': '0.00',
  'may_change': true,
});

class _Payments extends Fake
    implements PaymentsPhase3Repository, PaymentReassignmentPreviewRepository {
  int requests = 0;
  int previews = 0;
  Future<PaymentReassignmentPreview> Function()? previewResult;

  @override
  Future<PaymentReassignmentPreview> previewPaymentReassignment({
    required String siteId,
    required String receipt,
    required String targetUnitId,
    required String targetPayerRole,
    required String targetPayerName,
    required String reason,
  }) async {
    expect(siteId, 'site-1');
    expect(receipt, 'TAH-1');
    expect(targetUnitId, '2');
    expect(targetPayerRole, 'OWNER');
    expect(targetPayerName, 'Owner 2');
    expect(reason, 'Wrong flat');
    previews++;
    return previewResult != null ? await previewResult!() : _preview();
  }

  int decisionCount = 0;
  bool stepUp = false;
  bool stepUpOnce = false;
  bool requestNeedsStepUp = false;
  bool canApprove = true;
  bool? approved;
  String? target;
  String? reason;
  String expectedRole = 'OWNER';
  String expectedName = 'Owner 2';

  @override
  Future<PaymentReassignment> requestPaymentReassignment({
    required String siteId,
    required String receipt,
    required String targetUnitId,
    required String targetPayerRole,
    required String targetPayerName,
    required String reason,
  }) async {
    expect(siteId, 'site-1');
    expect(receipt, 'TAH-1');
    expect(targetPayerRole, expectedRole);
    expect(targetPayerName, expectedName);
    requests++;
    if (requestNeedsStepUp) {
      requestNeedsStepUp = false;
      throw const ApiException(
        statusCode: 403,
        code: 'STEP_UP_REQUIRED',
        message: 'Verification required',
      );
    }
    target = targetUnitId;
    this.reason = reason;
    return _pending();
  }

  @override
  Future<List<PaymentReassignment>> paymentReassignments() async =>
      approved == null ? [_pending(canApprove: canApprove)] : [];

  @override
  Future<void> decidePaymentReassignment(
    String id, {
    required String siteId,
    required bool approve,
    String? note,
  }) async {
    expect(id, 'PRG-1');
    expect(siteId, 'site-1');
    decisionCount++;
    if (stepUp) {
      if (stepUpOnce) stepUp = false;
      throw const ApiException(
        statusCode: 403,
        code: 'STEP_UP_REQUIRED',
        message: 'Verification required',
      );
    }
    approved = approve;
  }
}

void main() {
  test('reassignment API sends scoped request and decision and reads exact amounts', () async {
    final calls = <http.Request>[];
    final item = {
      'id': 'PRG-1',
      'site_id': 'site-1',
      'original_receipt_number': 'TAH-1',
      'original_unit_id': '1',
      'target_unit_id': '2',
      'target_payer_role': 'OWNER',
      'target_payer_name': 'Owner 2',
      'amount': '123.45',
      'reason': 'Wrong flat',
      'status': 'PENDING',
      'requested_by': 'manager-1',
    };
    final repo = ApiPaymentsPhase3Repository(
      client: SitePulseApiClient(
        transport: MockClient((request) async {
          calls.add(request);
          return http.Response(
            jsonEncode(request.method == 'GET' ? [item] : item),
            request.method == 'POST' &&
                    request.url.path.endsWith('/reassignments')
                ? 201
                : 200,
            headers: {'content-type': 'application/json'},
          );
        }),
      ),
    );
    final created = await repo.requestPaymentReassignment(
      siteId: 'site-1',
      receipt: 'TAH-1',
      targetUnitId: '2',
      targetPayerRole: 'OWNER',
      targetPayerName: 'Owner 2',
      reason: 'Wrong flat',
    );
    expect(created.amount, Decimal.parse('123.45'));
    expect(calls.first.url.path, '/api/v1/payments/reassignments');
    expect(jsonDecode(calls.first.body), {
      'site_id': 'site-1',
      'receipt': 'TAH-1',
      'target_unit_id': '2',
      'target_payer_role': 'OWNER',
      'target_payer_name': 'Owner 2',
      'reason': 'Wrong flat',
    });
    expect((await repo.paymentReassignments()).single.id, 'PRG-1');
    await repo.decidePaymentReassignment(
      'PRG-1',
      siteId: 'site-1',
      approve: false,
      note: 'Mismatch',
    );
    expect(calls.last.url.path, '/api/v1/payments/reassignments/PRG-1/decide');
    expect(jsonDecode(calls.last.body), {
      'site_id': 'site-1',
      'approve': false,
      'decision_note': 'Mismatch',
    });
  });

  test(
    'preview API sends the proposed request and preserves decimal amounts',
    () async {
      late http.Request call;
      final repo = ApiPaymentsPhase3Repository(
        client: SitePulseApiClient(
          transport: MockClient((request) async {
            call = request;
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'due_id': 'due-1',
                    'period': '2026-09',
                    'expense_type': 'OPERATIONAL_DUES',
                    'debtor_type': 'OWNER',
                    'applied_principal': '1234567890123.01',
                    'applied_penalty': '0.09',
                    'remaining': '25.45',
                  },
                ],
                'advance': '0.01',
                'excess': '0.00',
                'may_change': true,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        ),
      );
      final result = await repo.previewPaymentReassignment(
        siteId: 'site-1',
        receipt: 'TAH-1',
        targetUnitId: '2',
        targetPayerRole: 'OWNER',
        targetPayerName: 'Owner 2',
        reason: 'Wrong flat',
      );
      expect(call.method, 'POST');
      expect(call.url.path, '/api/v1/payments/reassignments/preview');
      expect(jsonDecode(call.body), {
        'site_id': 'site-1',
        'receipt': 'TAH-1',
        'target_unit_id': '2',
        'target_payer_role': 'OWNER',
        'target_payer_name': 'Owner 2',
        'target_due_ids': <String>[],
        'reason': 'Wrong flat',
      });
      expect(result.items.single.applied, Decimal.parse('1234567890123.10'));
      expect(result.advance, Decimal.parse('0.01'));
      expect(result.mayChange, isTrue);
    },
  );

  // covers: SC-07-27-09
  testWidgets(
    'preview requires valid input and shows indicative allocation precisely',
    (tester) async {
      final repo = _Payments();
      await tester.pumpWidget(
        MaterialApp(
          home: PaymentReassignmentRequestPage(
            receipt: PaymentReceiptDto.fromJson({
              'site_id': 'site-1',
              'unit_id': '1',
              'receipt_number': 'TAH-1',
              'payer_role': 'OWNER',
              'total_amount': '123.45',
            }),
            repository: repo,
            residents: _Residents(),
            statements: _Statements(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('reassignment_preview_load'));
      expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
      await tester.tap(find.byKey(const Key('reassignment_target_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reassignment_unit_2')));
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
      await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
      await tester.pumpAndSettle();
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(repo.previews, 1);
      expect(find.text('Tahmini dağılım'), findsOneWidget);
      expect(
        find.textContaining('Dağılım onaydan önce değişebilir'),
        findsOneWidget,
      );
      expect(find.textContaining('Ana para:'), findsOneWidget);
      expect(find.textContaining('100,01'), findsOneWidget);
      expect(find.textContaining('0,09'), findsOneWidget);
      expect(find.textContaining('25,45'), findsOneWidget);
      expect(find.textContaining('23,35'), findsOneWidget);
      expect(find.textContaining('Ekim 2026'), findsNothing);
      final target = find.byKey(const Key('reassignment_target_unit'));
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reassignment_unit_3')));
      await tester.pumpAndSettle();
      expect(find.text('Tahmini dağılım'), findsNothing);
    },
  );

  testWidgets('preview retries only after successful step-up', (tester) async {
    final repo = _Payments();
    var verified = 0;
    repo.previewResult = () async {
      if (repo.previews == 1) {
        throw ApiException(statusCode: 403, code: 'STEP_UP_REQUIRED', message: 'Verification required');
      }
      return _preview();
    };
    await tester.pumpWidget(MaterialApp(home: PaymentReassignmentRequestPage(
      receipt: PaymentReceiptDto.fromJson({
        'site_id': 'site-1', 'unit_id': '1', 'receipt_number': 'TAH-1',
        'payer_role': 'OWNER', 'total_amount': '123.45',
      }),
      repository: repo, residents: _Residents(), statements: _Statements(),
      verifyStepUp: (_) async { verified++; return true; },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_unit_2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('reassignment_preview_load'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(verified, 1);
    expect(repo.previews, 2);
    expect(find.text('Tahmini dağılım'), findsOneWidget);
  });

  testWidgets('preview does not retry if input changes during step-up', (tester) async {
    final repo = _Payments();
    final verification = Completer<bool>();
    repo.previewResult = () async => throw const ApiException(
      statusCode: 403, code: 'STEP_UP_REQUIRED', message: 'Verification required',
    );
    await tester.pumpWidget(MaterialApp(home: PaymentReassignmentRequestPage(
      receipt: PaymentReceiptDto.fromJson({
        'site_id': 'site-1', 'unit_id': '1', 'receipt_number': 'TAH-1',
        'payer_role': 'OWNER', 'total_amount': '123.45',
      }),
      repository: repo, residents: _Residents(), statements: _Statements(),
      verifyStepUp: (_) => verification.future,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_unit_2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('reassignment_preview_load'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await tester.enterText(find.byType(TextFormField).last, 'Changed reason');
    verification.complete(true);
    await tester.pumpAndSettle();
    expect(repo.previews, 1);
    expect(find.text('Tahmini dağılım'), findsNothing);
  });

  testWidgets(
    'changing input discards in-flight previews and errors can be retried',
    (tester) async {
      final pending = Completer<PaymentReassignmentPreview>();
      final repo = _Payments()..previewResult = () => pending.future;
      await tester.pumpWidget(
        MaterialApp(
          home: PaymentReassignmentRequestPage(
            receipt: PaymentReceiptDto.fromJson({
              'site_id': 'site-1',
              'unit_id': '1',
              'receipt_number': 'TAH-1',
              'payer_role': 'OWNER',
              'total_amount': '123.45',
            }),
            repository: repo,
            residents: _Residents(),
            statements: _Statements(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reassignment_target_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reassignment_unit_2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('reassignment_preview_load'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).last, 'New reason');
      await tester.pump();
      pending.complete(_preview());
      await tester.pumpAndSettle();
      expect(find.text('Tahmini dağılım'), findsNothing);
      await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
      repo.previewResult = () async => throw Exception('Unavailable');
      await tester.pumpAndSettle();
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining('Önizleme alınamadı'), findsOneWidget);
      repo.previewResult = null;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining('Önizleme alınamadı'), findsNothing);
      expect(find.text('Tahmini dağılım'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).last, 'Changed');
      await tester.pumpAndSettle();
      expect(find.text('Tahmini dağılım'), findsNothing);
    },
  );

  for (final role in ['OWNER', 'TENANT']) {
    testWidgets('defaults to the source $role when both target parties exist', (
      tester,
    ) async {
      // covers: SC-09-09-08
      final repo = _Payments()
        ..expectedRole = role
        ..expectedName = role == 'OWNER' ? 'Owner 2' : 'Tenant 2';
      final receipt = PaymentReceiptDto.fromJson({
        'site_id': 'site-1',
        'unit_id': '1',
        'receipt_number': 'TAH-1',
        'payer_role': role,
        'total_amount': '123.45',
      });
      await tester.pumpWidget(
        MaterialApp(
          home: PaymentReassignmentRequestPage(
            receipt: receipt,
            repository: repo,
            residents: _Residents(tenant: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reassignment_target_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reassignment_unit_2')));
      await tester.pumpAndSettle();
      expect(find.text(repo.expectedName), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
      await tester.tap(find.byKey(const Key('reassignment_request_submit')));
      await tester.pumpAndSettle();
      expect(repo.requests, 1);
    });
  }

  // covers: SC-09-09-08
  testWidgets('requires a choice when the source role is unknown', (
    tester,
  ) async {
    final repo = _Payments();
    final receipt = PaymentReceiptDto.fromJson({
      'site_id': 'site-1',
      'unit_id': '1',
      'receipt_number': 'TAH-1',
      'payer_role': 'UNKNOWN',
      'total_amount': '123.45',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentRequestPage(
          receipt: receipt,
          repository: repo,
          residents: _Residents(tenant: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_unit_2')));
    await tester.pumpAndSettle();
    expect(find.text('Hedef borçluyu seç'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).first)
          .controller!
          .text,
      isEmpty,
    );
    await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
    await tester.tap(find.byKey(const Key('reassignment_request_submit')));
    await tester.pumpAndSettle();
    expect(repo.requests, 0);
  });

  // covers: SC-09-09-09
  testWidgets('the picked flat shows at once and submit waits for its debt', (
    tester,
  ) async {
    final debt = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentRequestPage(
          receipt: PaymentReceiptDto.fromJson({
            'site_id': 'site-1',
            'unit_id': '1',
            'receipt_number': 'TAH-1',
            'payer_role': 'OWNER',
            'total_amount': '1522.50',
          }),
          repository: _Payments(),
          residents: _Residents(tenant: true),
          statements: _Statements(ready: debt.future),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_unit_2')));
    await tester.pump(const Duration(seconds: 1));

    ElevatedButton submit() =>
        tester.widget(find.byKey(const Key('reassignment_request_submit')));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(submit().onPressed, isNull);

    debt.complete();
    await tester.pumpAndSettle();
    expect(find.text('Kiracı'), findsOneWidget);
    expect(submit().onPressed, isNotNull);
    // The floating label of the next field stays clear of the debt line.
    final debtLine = find.byKey(const Key('reassignment_target_debt'));
    final name = find.ancestor(
      of: find.text('Hedef ödeyen adı'),
      matching: find.byType(TextFormField),
    );
    expect(
      tester.getTopLeft(name).dy - tester.getBottomLeft(debtLine).dy,
      greaterThanOrEqualTo(12),
    );
  });

  // covers: SC-09-09-09
  testWidgets('an owner-paid receipt defaults to the target flat debtor', (
    tester,
  ) async {
    final receipt = PaymentReceiptDto.fromJson({
      'site_id': 'site-1',
      'unit_id': '1',
      'receipt_number': 'TAH-1',
      'payer_role': 'OWNER',
      'total_amount': '1522.50',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentRequestPage(
          receipt: receipt,
          repository: _Payments(),
          residents: _Residents(tenant: true),
          statements: _Statements(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_unit_2')));
    await tester.pumpAndSettle();

    expect(find.text('Kiracı'), findsOneWidget);
    expect(find.text('Hedef borçlunun açık borcu: ₺1.522,50'), findsOneWidget);
  });

  // covers: SC-09-09-08
  testWidgets('keeps an explicitly selected role when the target changes', (
    tester,
  ) async {
    final repo = _Payments();
    final receipt = PaymentReceiptDto.fromJson({
      'site_id': 'site-1',
      'unit_id': '1',
      'receipt_number': 'TAH-1',
      'payer_role': 'TENANT',
      'total_amount': '123.45',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentRequestPage(
          receipt: receipt,
          repository: repo,
          residents: _Residents(tenant: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_role')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kat Maliki').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_unit_2')));
    await tester.pumpAndSettle();
    expect(find.text('Owner 2'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
    await tester.tap(find.byKey(const Key('reassignment_request_submit')));
    await tester.pumpAndSettle();
    expect(repo.requests, 1);
  });

  // covers: SC-09-09-08
  testWidgets('reselects an available debtor when the target changes', (
    tester,
  ) async {
    final repo = _Payments()..expectedName = 'Owner 3';
    final receipt = PaymentReceiptDto.fromJson({
      'site_id': 'site-1',
      'unit_id': '1',
      'receipt_number': 'TAH-1',
      'payer_role': 'TENANT',
      'total_amount': '123.45',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentRequestPage(
          receipt: receipt,
          repository: repo,
          residents: _Residents(tenant: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_unit_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_role')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kiracı').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_unit_3')));
    await tester.pumpAndSettle();
    expect(find.text('Owner 3'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
    await tester.tap(find.byKey(const Key('reassignment_request_submit')));
    await tester.pumpAndSettle();
    expect(repo.requests, 1);
  });

  // covers: SC-09-09-04
  testWidgets('request validates and submits the selected target', (
    tester,
  ) async {
    final repo = _Payments();
    final receipt = PaymentReceiptDto.fromJson({
      'site_id': 'site-1',
      'unit_id': '1',
      'receipt_number': 'TAH-1',
      'total_amount': '123.45',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentRequestPage(
          receipt: receipt,
          repository: repo,
          residents: _Residents(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_request_submit')));
    await tester.pumpAndSettle();
    expect(repo.requests, 0);
    await tester.tap(find.byKey(const Key('reassignment_target_unit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reassignment_unit_1')), findsNothing);
    await tester.tap(find.byKey(const Key('reassignment_unit_2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
    await tester.tap(find.byKey(const Key('reassignment_request_submit')));
    await tester.pumpAndSettle();
    expect(repo.requests, 1);
    expect(repo.target, '2');
    expect(repo.reason, 'Wrong flat');
  });

  // covers: SC-09-09-07, SC-09-05-08
  testWidgets('accountant finance operations exposes reassignment and exit queues', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FinanceHubView(
              accountant: true,
              initialSection: FinanceSection.operations,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('finance_advance_exit_queue')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('finance_payment_reassignment_queue')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('finance_ops_heat')), findsOneWidget);
    expect(find.byKey(const Key('finance_seller_pays_queue')), findsNothing);
  });

  // covers: SC-09-09-06
  testWidgets('request retries after successful step-up', (tester) async {
    final repo = _Payments()..requestNeedsStepUp = true;
    var verified = 0;
    final receipt = PaymentReceiptDto.fromJson({
      'site_id': 'site-1',
      'unit_id': '1',
      'receipt_number': 'TAH-1',
      'total_amount': '123.45',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentRequestPage(
          receipt: receipt,
          repository: repo,
          residents: _Residents(),
          verifyStepUp: (_) async {
            verified++;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_unit_2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
    await tester.tap(find.byKey(const Key('reassignment_request_submit')));
    await tester.pumpAndSettle();
    expect(verified, 1);
    expect(repo.requests, 2);
    expect(repo.target, '2');
  });

  // covers: SC-09-09-06
  testWidgets('cancelling verification leaves the request unsubmitted', (
    tester,
  ) async {
    final repo = _Payments()..requestNeedsStepUp = true;
    final receipt = PaymentReceiptDto.fromJson({
      'site_id': 'site-1',
      'unit_id': '1',
      'receipt_number': 'TAH-1',
      'total_amount': '123.45',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentRequestPage(
          receipt: receipt,
          repository: repo,
          residents: _Residents(),
          verifyStepUp: (_) async => false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_target_unit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_unit_2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'Wrong flat');
    await tester.tap(find.byKey(const Key('reassignment_request_submit')));
    await tester.pumpAndSettle();
    expect(repo.requests, 1);
    expect(repo.target, isNull);
    expect(
      find.byKey(const Key('reassignment_request_submit')),
      findsOneWidget,
    );
  });

  // covers: SC-09-09-07
  testWidgets('requester sees who must approve instead of an unusable button', (
    tester,
  ) async {
    final repo = _Payments()..canApprove = false;
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentQueuePage(
          repository: repo,
          residents: _Residents(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reassignment_approve_PRG-1')), findsNothing);
    expect(find.textContaining('yetkili muhasebeci'), findsOneWidget);
    // Requesters may reject their own pending request to cancel it.
    final reject = find.byKey(const Key('reassignment_reject_PRG-1'));
    expect(reject, findsOneWidget);
    await tester.tap(reject);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_confirmation_confirm')));
    await tester.pumpAndSettle();
    expect(repo.approved, false);
  });

  // covers: SC-09-09-05
  testWidgets('approval retries only after successful verification', (
    tester,
  ) async {
    final repo = _Payments()
      ..stepUp = true
      ..stepUpOnce = true;
    var verified = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentQueuePage(
          repository: repo,
          residents: _Residents(),
          verifyStepUp: (_) async {
            verified++;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A Blok D:1 → A Blok D:2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reassignment_approve_PRG-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('(A Blok D:2)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn_confirmation_confirm')));
    await tester.pumpAndSettle();
    expect(verified, 1);
    expect(repo.decisionCount, 2);
    expect(repo.approved, true);
  });

  // covers: SC-09-09-05
  testWidgets('rejection requires confirmation', (tester) async {
    final repo = _Payments();
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentQueuePage(
          repository: repo,
          residents: _Residents(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_reject_PRG-1')));
    await tester.pumpAndSettle();
    expect(repo.decisionCount, 0);
    await tester.tap(find.byKey(const Key('btn_confirmation_confirm')));
    await tester.pumpAndSettle();
    expect(repo.approved, false);
    expect(find.text('Bekleyen ödeme aktarımı yok'), findsOneWidget);
  });

  // covers: SC-09-09-05
  testWidgets('review requires confirmation and refreshes the queue', (
    tester,
  ) async {
    final repo = _Payments();
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentQueuePage(
          repository: repo,
          residents: _Residents(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('TAH-1'), findsOneWidget);
    expect(find.byKey(const Key('reassignment_preview_PRG-1')), findsOneWidget);
    expect(find.textContaining('Eylül 2026'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reassignment_approve_PRG-1')));
    await tester.pumpAndSettle();
    expect(repo.decisionCount, 0);
    expect(find.textContaining('Dağılım:'), findsOneWidget);
    expect(find.textContaining('Eylül 2026'), findsWidgets);
    // covers: SC-09-09-12
    await tester.tap(find.byKey(const Key('btn_confirmation_confirm')));
    await tester.pumpAndSettle();
    expect(repo.approved, true);
    expect(find.text('Bekleyen ödeme aktarımı yok'), findsOneWidget);
  });

  // covers: SC-09-09-05
  testWidgets('step-up cancellation never retries approval', (tester) async {
    final repo = _Payments()..stepUp = true;
    await tester.pumpWidget(
      MaterialApp(
        home: PaymentReassignmentQueuePage(
          repository: repo,
          residents: _Residents(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reassignment_approve_PRG-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_confirmation_confirm')));
    await tester.pumpAndSettle();
    expect(find.byType(StepUpPromptPage), findsOneWidget);
    Navigator.of(tester.element(find.byType(StepUpPromptPage))).pop();
    await tester.pumpAndSettle();
    expect(repo.decisionCount, 1);
    expect(repo.approved, isNull);
  });
}
