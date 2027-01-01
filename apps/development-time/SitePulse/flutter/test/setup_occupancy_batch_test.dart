@Tags(['residents', 'ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/dues/correction_guidance_sheet.dart';
import 'package:sitepulse/ui/payments/advance_exit_settlement_queue.dart';
import 'package:sitepulse/ui/residents/land_share.dart';
import 'package:sitepulse/ui/residents/approve_registration_button.dart';
import 'package:sitepulse/ui/residents/tenant_approval_page.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/correction_guidance.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _Queue implements PaymentsPhase3Repository {
  int decideCalls = 0;
  bool approved = false;
  ApiException? firstError;
  ApiException? persistentError;

  @override
  Future<List<AdvanceExitSettlement>> advanceExitSettlements() async => approved
      ? const []
      : [
          AdvanceExitSettlement(
            id: 9,
            siteId: '1',
            unitId: '4',
            kind: 'PAYOUT',
            beneficiaryName: 'Selin Demir',
            beneficiaryPersonId: '20',
            sourceDebtor: 'TENANT',
            amount: Decimal.parse('377.50'),
            requestedBy: 'manager',
            status: 'PENDING',
          ),
        ];

  @override
  Future<void> decideAdvanceExitSettlement(
    int id, {
    required bool approve,
    String? paymentReference,
    String? note,
  }) async {
    decideCalls++;
    if (persistentError != null) throw persistentError!;
    if (decideCalls == 1 && firstError != null) {
      throw firstError!;
    }
    approved = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _QueueWithEligibility extends _Queue {
  _QueueWithEligibility({required this.callerCanApprove});

  final bool callerCanApprove;
  bool? lastApprove;
  String? lastPaymentReference;

  @override
  Future<List<AdvanceExitSettlement>> advanceExitSettlements() async => approved
      ? const []
      : [
          AdvanceExitSettlement(
            id: 9,
            siteId: '1',
            unitId: '4',
            kind: 'PAYOUT',
            beneficiaryName: 'Selin Demir',
            beneficiaryPersonId: '20',
            sourceDebtor: 'TENANT',
            amount: Decimal.parse('377.50'),
            requestedBy: 'manager',
            status: 'PENDING',
            callerCanApprove: callerCanApprove,
          ),
        ];

  @override
  Future<void> decideAdvanceExitSettlement(
    int id, {
    required bool approve,
    String? paymentReference,
    String? note,
  }) async {
    lastApprove = approve;
    lastPaymentReference = paymentReference;
    await super.decideAdvanceExitSettlement(
      id,
      approve: approve,
      paymentReference: paymentReference,
      note: note,
    );
  }
}

HomeOwnerItem _flat(
  int unitNo,
  String landShare, {
  String? tenant,
  int? tenantPersonId,
  String? tenantEmail,
}) => HomeOwnerItem(
  unitId: '$unitNo',
  siteId: '1',
  block: 'A Blok',
  unitNo: unitNo,
  floor: 1,
  ownerFullName: 'Burak Şahin',
  email: 'burak@example.com',
  phone: '05320000000',
  landShare: landShare,
  monthlyDues: Decimal.fromInt(1000),
  isResident: tenant == null,
  occupancyStatus: tenant == null ? 'OWNER_OCCUPIED' : 'TENANT_OCCUPIED',
  tenantFullName: tenant,
  tenantPersonId: tenantPersonId,
  tenantEmail: tenantEmail,
  mustChangePassword: false,
  createdAt: DateTime(2026),
);

void main() {
  // covers: SC-08-01-90
  test('#1816 land shares are shown out of the site total', () {
    expect(landShareValue('100/432'), 100);
    expect(landShareLabel(100, ['130/231', '1/231']), '100/231');
  });

  test('#1816 a flat left at 1 among 100 and 130 is an outlier', () {
    final flats = [_flat(1, '100/231'), _flat(2, '130/231'), _flat(3, '1/231')];
    expect(landShareOutliers(flats).map((h) => h.unitNo), [3]);
    expect(
      landShareHelp(flats.last, flats),
      contains('mevcut payı (1) korunur'),
    );
    expect(landShareHelp(flats.last, flats), contains('olağan pay 100'));
    expect(landShareHelp(null, flats), contains('olağan payı kullanılır'));
  });

  // covers: SC-08-03-06
  testWidgets('#1794 the exit-advance queue shows a pending request', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: AdvanceExitSettlementQueuePage(repository: _Queue())),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Hak sahibi: Selin Demir'), findsOneWidget);
    expect(find.text('Kişi kaydı: 20'), findsNothing);
    expect(
      find.byKey(const Key('advance_exit_approve_9')).hitTestable(),
      findsOneWidget,
    );
  });

  // covers: SC-09-05-07
  testWidgets(
    '#1975 sole manager exit-advance approval triggers step-up and retries',
    (tester) async {
      final queue = _Queue()
        ..firstError = ApiException(
          statusCode: 403,
          code: 'STEP_UP_REQUIRED',
          message: 'Recent password verification is required for sole-manager self-approval',
        );
      var prompted = false;
      await tester.pumpWidget(
        MaterialApp(
          home: AdvanceExitSettlementQueuePage(
            repository: queue,
            verifyStepUp: (_) async {
              prompted = true;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('advance_exit_payment_reference_9')),
        'REF-37750',
      );
      await tester.tap(find.byKey(const Key('advance_exit_approve_9')));
      await tester.pumpAndSettle();
      expect(prompted, isTrue);
      expect(queue.decideCalls, 2);
      expect(
        AppStrings.userErrorMessage(queue.firstError),
        AppStrings.soleManagerStepUpReason,
      );
      expect(find.text('Bekleyen çıkış avans talebi yok'), findsOneWidget);
      expect(find.text('Çıkış avans talebi onaylandı.'), findsOneWidget);
    },
  );

  testWidgets(
    '#1975 exit-advance queue default step-up prompt shows AppStrings.soleManagerStepUpReason',
    (tester) async {
      final queue = _Queue()
        ..firstError = ApiException(
          statusCode: 403,
          code: 'STEP_UP_REQUIRED',
          message: 'Recent password verification is required for sole-manager self-approval',
        );
      await tester.pumpWidget(
        MaterialApp(home: AdvanceExitSettlementQueuePage(repository: queue)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('advance_exit_payment_reference_9')),
        'REF-37750',
      );
      await tester.tap(find.byKey(const Key('advance_exit_approve_9')));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.soleManagerStepUpReason), findsOneWidget);
      Navigator.of(tester.element(find.byKey(const Key('step_up_password'))))
          .pop(false);
      await tester.pumpAndSettle();
      expect(queue.decideCalls, 1);
    },
  );

  testWidgets(
    '#1975 four-eyes denial shows distinct-manager message without step-up',
    (tester) async {
      final queue = _Queue()
        ..persistentError = ApiException(
          statusCode: 403,
          code: 'PERMISSION_DENIED',
          message: 'The approver must be a different person from the requester (four-eyes)',
        );
      var prompted = false;
      await tester.pumpWidget(
        MaterialApp(
          home: AdvanceExitSettlementQueuePage(
            repository: queue,
            verifyStepUp: (_) async {
              prompted = true;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('advance_exit_payment_reference_9')),
        'REF-37750',
      );
      await tester.tap(find.byKey(const Key('advance_exit_approve_9')));
      await tester.pumpAndSettle();
      expect(prompted, isFalse);
      expect(queue.decideCalls, 1);
      expect(
        find.text(
          'Talebi gönderen kişiden farklı bir yönetici onay vermelidir.',
        ),
        findsOneWidget,
      );
    },
  );

  // covers: SC-09-05-08
  testWidgets(
    '#2113 exit-advance queue hides Onayla with note for requester while keeping Reddet',
    (tester) async {
      final queue = _QueueWithEligibility(callerCanApprove: false);
      await tester.pumpWidget(
        MaterialApp(home: AdvanceExitSettlementQueuePage(repository: queue)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('advance_exit_approve_9')), findsNothing);
      expect(
        find.byKey(const Key('advance_exit_payment_reference_9')),
        findsNothing,
      );
      expect(
        find.text(
          'Bu talebi başka bir yönetici veya yetkili muhasebeci onaylamalıdır.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('advance_exit_reject_9')));
      await tester.pumpAndSettle();
      expect(queue.decideCalls, 1);
      expect(queue.lastApprove, isFalse);
      expect(find.text('Çıkış avans talebi reddedildi.'), findsOneWidget);
    },
  );

  // covers: SC-09-05-08
  testWidgets(
    '#2113 second approver sees Onayla and approves exit payout with reference',
    (tester) async {
      final queue = _QueueWithEligibility(callerCanApprove: true);
      await tester.pumpWidget(
        MaterialApp(home: AdvanceExitSettlementQueuePage(repository: queue)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('advance_exit_payment_reference_9')),
        'REF-1250',
      );
      await tester.tap(find.byKey(const Key('advance_exit_approve_9')));
      await tester.pumpAndSettle();
      expect(queue.decideCalls, 1);
      expect(queue.lastApprove, isTrue);
      expect(queue.lastPaymentReference, 'REF-1250');
      expect(find.text('Çıkış avans talebi onaylandı.'), findsOneWidget);
    },
  );

  // covers: SC-07-11-93
  testWidgets('#1722 approval tags are text, not chips', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CorrectionGuidanceSheet(
              periodName: 'Ekim 2026',
              debtContext: ClosedDebtContext(
                periodClosed: true,
                fiscalYearLocked: false,
                hasOpenMonth: true,
                debtStatus: ClosedDebtStatus.pending,
                paidTotal: Decimal.zero,
                unpaidLateFee: Decimal.zero,
                isOperationalDues: true,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text(AppStrings.correctionGuidanceReadOnly), findsOneWidget);
    expect(find.text('Dört göz onayı'), findsWidgets);
    expect(find.byType(Chip), findsNothing);
  });

  // covers: SC-04-05-08
  testWidgets('owner approval previews the flat and can be cancelled', (tester) async {
    var approvals = 0;
    final request = RegistrationRequestItem(
      id: 'owner1', block: 'A Blok', unitNo: 3, floor: 1,
      fullName: 'Deniz Ak', email: 'deniz@example.com', phone: '05320000001',
      isResident: false, duesAmount: Decimal.fromInt(1000), timeAgoStr: '',
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ApproveRegistrationButton(
      request: request,
      homeOwners: () => [_flat(3, '1/1')],
      loadHomeOwners: () async {},
      occupancyState: (_) async => null,
      approve: (_) async => approvals++,
    ))));
    final approve = find.text('Onayla & Şifre Üret');
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(find.textContaining('Kat maliki: Burak Şahin'), findsOneWidget);
    expect(find.textContaining('Deniz Ak kat maliki ve oturan'), findsOneWidget);
    expect(find.textContaining('site tarihine göre bugünden itibaren'), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn_cancel_owner_approval')));
    await tester.pumpAndSettle();
    expect(approvals, 0);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_confirm_owner_approval')));
    await tester.pumpAndSettle();
    expect(approvals, 1);
  });

  testWidgets('owner approval describes unavailable, tenant and vacant states', (tester) async {
    final request = RegistrationRequestItem(
      id: 'owner2', block: 'A Blok', unitNo: 3, floor: 1,
      fullName: 'Deniz Ak', email: 'deniz@example.com', phone: '05320000001',
      isResident: false, duesAmount: Decimal.fromInt(1000), timeAgoStr: '',
    );
    final cases = <(HomeOwnerItem?, String)>[
      (null, 'Dairenin kayıtlı durumu alınamadı.'),
      (_flat(3, '1/1', tenant: 'Selin Demir'), 'Oturan: Selin Demir'),
      (_flat(3, '1/1').copyWith(occupancyStatus: 'VACANT', isResident: false), 'Oturan: daire boş'),
    ];
    for (final (unit, expected) in cases) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ApproveRegistrationButton(
        request: request,
        homeOwners: () => unit == null ? [] : [unit],
        loadHomeOwners: () async {}, occupancyState: (_) async => null,
        approve: (_) async {},
      ))));
      await tester.tap(find.text('Onayla & Şifre Üret'));
      await tester.pumpAndSettle();
      expect(find.textContaining(expected), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_cancel_owner_approval')));
      await tester.pumpAndSettle();
    }
  });

  // covers: SC-04-05-06
  testWidgets('#1747 tenant approval states before, after and the date', (
    tester,
  ) async {
    DateTime? confirmed;
    final request = RegistrationRequestItem(
      id: 'r1',
      block: 'A Blok',
      unitNo: 3,
      floor: 1,
      fullName: 'Deniz Ak',
      email: 'deniz@example.com',
      phone: '05320000001',
      isResident: true,
      duesAmount: Decimal.fromInt(1000),
      timeAgoStr: '',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => confirmed = await Navigator.push<DateTime>(
              context,
              MaterialPageRoute<DateTime>(
                builder: (_) => TenantApprovalPage(
                  request: request,
                  unit: _flat(3, '1/1'),
                  serverToday: DateTime(2026, 12, 20),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Oturan: Burak Şahin (kat maliki)'),
      findsOneWidget,
    );
    expect(find.textContaining('Oturan: Deniz Ak (kiracı)'), findsOneWidget);
    expect(find.text('20.12.2026'), findsOneWidget);
    await tester.tap(find.byKey(const Key(TenantApprovalPage.confirmId)));
    await tester.pumpAndSettle();
    expect(confirmed, DateTime(2026, 12, 20));
  });

  // covers: SC-08-04-03
  test('#1791 a future-date refusal is explained in Turkish', () {
    expect(
      AppStrings.localizedErrorMessage(
        null,
        fallback: 'The effective date 2026-12-24 is in the future',
      ),
      contains('Geçerlilik tarihi (24.12.2026)'),
    );
  });

  // covers: SC-08-04-03
  test('a move-in before the vacancy is explained in Turkish', () {
    expect(
      AppStrings.localizedErrorMessage(
        null,
        fallback:
            'The effective date 2026-12-01 is before the unit became vacant '
            'on 2026-12-24',
      ),
      contains('(24.12.2026) önce olamaz'),
    );
  });

  // covers: SC-04-05-06
  testWidgets('a flat that has a tenant cannot be confirmed', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TenantApprovalPage(
          request: RegistrationRequestItem(
            id: 'r2',
            block: 'A Blok',
            unitNo: 3,
            floor: 1,
            fullName: 'Deniz Ak',
            email: 'deniz@example.com',
            phone: '05320000001',
            isResident: true,
            duesAmount: Decimal.fromInt(1000),
            timeAgoStr: '',
          ),
          unit: _flat(3, '1/1', tenant: 'Selin Demir'),
          serverToday: DateTime(2026, 12, 20),
        ),
      ),
    );
    final confirm = tester.widget<ElevatedButton>(
      find.byKey(const Key(TenantApprovalPage.confirmId)),
    );
    expect(confirm.onPressed, isNull);
  });

  // covers: SC-04-05-07
  testWidgets(
    'the current tenant can receive a login without changing occupancy',
    (tester) async {
      final request = RegistrationRequestItem(
        id: 'r3',
        block: 'A Blok',
        unitNo: 3,
        floor: 1,
        fullName: 'Deniz Ak',
        email: 'deniz@example.com',
        phone: '',
        isResident: true,
        duesAmount: Decimal.zero,
        timeAgoStr: '',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TenantApprovalPage(
            request: request,
            unit: _flat(3, '1/1', tenant: 'Deniz Ak', tenantPersonId: 42),
          ),
        ),
      );
      expect(
        find.textContaining('Mevcut kiracı kaydı korunur'),
        findsOneWidget,
      );
      final confirm = tester.widget<ElevatedButton>(
        find.byKey(const Key(TenantApprovalPage.confirmId)),
      );
      expect(confirm.onPressed, isNotNull);
    },
  );
  testWidgets(
    'matching name with a different tenant email cannot be approved',
    (tester) async {
      final request = RegistrationRequestItem(
        id: 'r4',
        block: 'A Blok',
        unitNo: 3,
        floor: 1,
        fullName: 'Deniz Ak',
        email: 'deniz@example.com',
        phone: '',
        isResident: true,
        duesAmount: Decimal.zero,
        timeAgoStr: '',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TenantApprovalPage(
            request: request,
            unit: _flat(
              3,
              '1/1',
              tenant: 'Deniz Ak',
              tenantPersonId: 42,
              tenantEmail: 'other@example.com',
            ),
          ),
        ),
      );
      expect(
        tester
            .widget<ElevatedButton>(
              find.byKey(const Key(TenantApprovalPage.confirmId)),
            )
            .onPressed,
        isNull,
      );
    },
  );
}
