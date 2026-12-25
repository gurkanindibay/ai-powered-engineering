@Tags(['residents', 'ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/dues/correction_guidance_sheet.dart';
import 'package:sitepulse/ui/payments/advance_exit_settlement_queue.dart';
import 'package:sitepulse/ui/residents/land_share.dart';
import 'package:sitepulse/ui/residents/tenant_approval_page.dart';
import 'package:sitepulse_domain/domain/models/correction_guidance.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _Queue implements PaymentsPhase3Repository {
  @override
  Future<List<AdvanceExitSettlement>> advanceExitSettlements() async => [
    AdvanceExitSettlement(
      id: 9,
      siteId: '1',
      unitId: '4',
      kind: 'PAYOUT',
      beneficiaryName: 'Selin Demir',
      sourceDebtor: 'TENANT',
      amount: Decimal.parse('377.50'),
      requestedBy: 'manager',
      status: 'PENDING',
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

HomeOwnerItem _flat(int unitNo, String landShare, {String? tenant}) =>
    HomeOwnerItem(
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
    expect(
      find.byKey(const Key('advance_exit_approve_9')).hitTestable(),
      findsOneWidget,
    );
  });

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
    expect(find.text('2026-12-20'), findsOneWidget);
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
      contains('Geçerlilik tarihi (2026-12-24)'),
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
      contains('(2026-12-24) önce olamaz'),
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
}
