@Tags(['finance', 'ui'])
library;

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
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

HomeOwnerItem _unit(String id) => HomeOwnerItem(
  unitId: id,
  siteId: 'site-1',
  block: 'A',
  unitNo: int.parse(id),
  floor: 1,
  ownerFullName: 'Owner $id',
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
  @override
  Future<List<HomeOwnerItem>> homeOwners(String siteId) async {
    expect(siteId, 'site-1');
    return [_unit('1'), _unit('2')];
  }
}

class _Payments extends Fake implements PaymentsPhase3Repository {
  int requests = 0;
  int decisionCount = 0;
  bool stepUp = false;
  bool stepUpOnce = false;
  bool requestNeedsStepUp = false;
  bool canApprove = true;
  bool? approved;
  String? target;
  String? reason;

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
    expect(targetPayerRole, 'OWNER');
    expect(targetPayerName, 'Owner 2');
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

  // covers: SC-09-09-07
  testWidgets('accountant finance operations exposes reassignment queue', (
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
      find.byKey(const Key('finance_payment_reassignment_queue')),
      findsOneWidget,
    );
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
    expect(find.text('A D:1 → A D:2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reassignment_approve_PRG-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('(A D:2)'), findsOneWidget);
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
    await tester.tap(find.byKey(const Key('reassignment_approve_PRG-1')));
    await tester.pumpAndSettle();
    expect(repo.decisionCount, 0);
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
