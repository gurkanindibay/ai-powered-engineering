import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/ui/components/dues/closed_period_page.dart';
import 'package:sitepulse/ui/components/dues/auditor_closed_periods.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _Repository implements PaymentsPhase3Repository {
  @override
  Future<List<PeriodSnapshot>> billingPeriodSnapshots(String periodId) async =>
      [
        PeriodSnapshot(
          version: 1,
          closedBy: 'A',
          closedAt: DateTime.utc(2026),
          accrued: Decimal.parse('100'),
          collected: Decimal.parse('20'),
          outstanding: Decimal.parse('80'),
          corrections: Decimal.zero,
        ),
        PeriodSnapshot(
          version: 2,
          closedBy: 'B',
          closedAt: DateTime.utc(2026, 2),
          accrued: Decimal.parse('125'),
          collected: Decimal.parse('30'),
          outstanding: Decimal.parse('95'),
          corrections: Decimal.zero,
          changeNote: 'Late supplier invoice added',
        ),
      ];

  @override
  Future<DuesPeriodCollection> billingPeriodCollection(String periodId) async =>
      DuesPeriodCollection(
        periodId: periodId,
        accrued: Decimal.parse('125'),
        collectedByClose: Decimal.parse('30'),
        collectedAfterClose: Decimal.parse('7'),
        lateFeesAfterClose: Decimal.zero,
        correctionsAfterClose: Decimal.zero,
        currentOutstanding: Decimal.parse('88'),
        unitsOwing: 1,
        collectedPercent: Decimal.zero,
        perUnit: [
          PeriodUnitCollection(
            unitLabel: 'A-1',
            accrued: Decimal.parse('125'),
            lateFees: Decimal.parse('25'),
            collected: Decimal.parse('37'),
            outstanding: Decimal.parse('88'),
          ),
        ],
        finding: PeriodFinding(
          comment: 'Missing invoice',
          authorName: 'Ayşe Yılmaz',
          recordedAt: DateTime.utc(2026, 3),
        ),
      );

  final List<int?> downloadedVersions = [];

  @override
  Future<List<int>> closingPackPdf(String periodId, int? version) async {
    downloadedVersions.add(version);
    return const [37, 80, 68, 70];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PeriodRepository implements AccountantRepository {
  String reviewStatus = 'AWAITING_REVIEW';
  final List<String> reviews = [];

  @override
  Future<void> reviewPeriod(
    String periodId,
    String status, {
    String? comment,
  }) async {
    reviews.add('$periodId:$status');
    reviewStatus = status;
  }

  @override
  Future<List<DuesPeriodItem>> periods(String? siteId) async => [
    DuesPeriodItem(
      id: 'p1',
      siteId: 's1',
      periodName: '2026-01',
      dueDate: DateTime(2026),
      status: 'CLOSED',
      reviewStatus: reviewStatus,
    ),
    DuesPeriodItem(
      id: 'p2',
      siteId: 's1',
      periodName: '2026-02',
      dueDate: DateTime(2026, 2),
      status: 'OPEN',
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RetryPeriodRepository extends _PeriodRepository {
  int attempts = 0;

  @override
  Future<List<DuesPeriodItem>> periods(String? siteId) async {
    expect(siteId, isNull);
    if (++attempts == 1) throw StateError('offline');
    return super.periods(siteId);
  }
}

class _InboxOrderingRepository extends _PeriodRepository {
  @override
  Future<List<DuesPeriodItem>> periods(String? siteId) async => [
    DuesPeriodItem(
      id: 'p-newer',
      siteId: 's1',
      periodName: '2026-01',
      dueDate: DateTime(2026),
      status: 'CLOSED',
      reviewStatus: 'AWAITING_REVIEW',
    ),
    DuesPeriodItem(
      id: 'p-open',
      siteId: 's1',
      periodName: '2026-02',
      dueDate: DateTime(2026, 2),
      status: 'OPEN',
    ),
    DuesPeriodItem(
      id: 'p-older',
      siteId: 's1',
      periodName: '2025-12',
      dueDate: DateTime(2025, 12),
      status: 'CLOSED',
      reviewStatus: 'AWAITING_REVIEW',
    ),
  ];
}

void main() {
  // covers: SC-07-25-13
  testWidgets('auditor reviews from the closed month detail', (tester) async {
    final periods = _PeriodRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: ClosedPeriodPage(
          period: (await periods.periods(
            null,
          )).firstWhere((item) => item.periodStatus == DuesPeriodStatus.closed),
          repository: _Repository(),
          reviewRepository: periods,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final review = find.byKey(const Key('closed_period_review'));
    await tester.ensureVisible(review);
    await tester.tap(review);
    await tester.pumpAndSettle();

    expect(periods.reviews, isNotEmpty);
    expect(review, findsNothing);
  });

  // covers: SC-07-25-01
  testWidgets(
    'auditor inbox lists closed months newest first and excludes open months',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AuditorClosedPeriods(periods: _InboxOrderingRepository()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2025-12'), findsOneWidget);
      expect(find.text('2026-01'), findsOneWidget);
      expect(find.text('2026-02'), findsNothing);
      final olderY = tester.getTopLeft(find.text('2025-12')).dy;
      final newerY = tester.getTopLeft(find.text('2026-01')).dy;
      expect(newerY, lessThan(olderY));
    },
  );

  // covers: SC-07-25-19
  testWidgets('auditor inbox keeps locked months, read only, by year', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AuditorClosedPeriods(
            periods: _LockedInboxRepository(),
            packs: _Repository(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Aralık 2027'), findsOneWidget);
    expect(find.text('Kilitli'), findsOneWidget);
    expect(find.text('2027'), findsOneWidget);
    expect(find.text('2026'), findsOneWidget);
    expect(find.byKey(const Key('auditor_review_locked')), findsNothing);
    expect(find.byKey(const Key('auditor_finding_locked')), findsNothing);
    expect(find.byKey(const Key('auditor_review_closed')), findsOneWidget);
  });

  testWidgets('auditor can retry a failed period list', (tester) async {
    final periods = _RetryPeriodRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AuditorClosedPeriods(periods: periods)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Kapalı dönemler yüklenemedi.'), findsOneWidget);
    await tester.tap(find.text('Tekrar Dene'));
    await tester.pumpAndSettle();
    expect(find.text('2026-01'), findsOneWidget);
    expect(periods.attempts, 2);
  });

  // covers: SC-07-25-02
  testWidgets('auditor reviews a closed month directly from the inbox', (
    tester,
  ) async {
    final periods = _PeriodRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AuditorClosedPeriods(periods: periods, packs: _Repository()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auditor_review_p1')));
    await tester.pumpAndSettle();
    expect(periods.reviews, ['p1:REVIEWED']);
    expect(find.byKey(const Key('auditor_review_p1')), findsNothing);
    expect(
      find.text(AppStrings.auditorReviewMarked('2026-01')),
      findsOneWidget,
    );
    expect(find.text(AppStrings.auditorReviewSaveFailed), findsNothing);
  });

  testWidgets('auditor can raise and resolve a finding', (tester) async {
    final periods = _PeriodRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AuditorClosedPeriods(periods: periods, packs: _Repository()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The row shows the status, the month totals and a pack shortcut.
    expect(find.textContaining('Tahsilat:'), findsOneWidget);
    expect(find.byKey(const Key('auditor_pack_p1')), findsOneWidget);
    expect(find.text('Kapanış paketi (PDF)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('auditor_finding_p1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Missing invoice');
    await tester.pump();
    await tester.tap(find.text('Bildir'));
    await tester.pumpAndSettle();
    // Nothing is written until the confirmation that names the month.
    expect(periods.reviews, isEmpty);
    expect(find.textContaining('2026-01 dönemi için'), findsOneWidget);
    await tester.tap(find.text(AppStrings.auditorFindingConfirmAction));
    await tester.pumpAndSettle();
    expect(periods.reviews, ['p1:FINDING_RAISED']);
    await tester.tap(find.byKey(const Key('auditor_resolve_p1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Invoice attached');
    await tester.pump();
    await tester.tap(find.text(AppStrings.auditorResolveConfirmAction));
    await tester.pumpAndSettle();
    expect(periods.reviews, ['p1:FINDING_RAISED']);
    await tester.tap(find.text(AppStrings.auditorResolveConfirmAction).last);
    await tester.pumpAndSettle();
    expect(periods.reviews, ['p1:FINDING_RAISED', 'p1:FINDING_RESOLVED']);
  });

  testWidgets('the month page shows the recorded finding', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ClosedPeriodPage(
          period: DuesPeriodItem(
            id: 'p1',
            siteId: 's1',
            periodName: '2026-01',
            dueDate: DateTime(2026),
            status: 'CLOSED',
            reviewStatus: 'FINDING_RAISED',
          ),
          repository: _Repository(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bulgu: Missing invoice'), findsOneWidget);
    expect(find.text('A-1'), findsOneWidget);
    expect(find.text('Tahakkuk'), findsWidgets);
    // covers: SC-07-25-29
    expect(find.text('Gecikme bedeli'), findsWidgets);
    expect(find.textContaining('₺25,00'), findsWidgets);
    expect(find.textContaining('Bildiren: Ayşe Yılmaz'), findsOneWidget);
  });

  // covers: SC-07-14-14
  testWidgets('the month history shows the what-changed note of a re-close', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AuditorClosedPeriods(
            periods: _PeriodRepository(),
            packs: _Repository(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026-01'));
    await tester.pumpAndSettle();
    expect(
      find.text('Ne değişti: Late supplier invoice added'),
      findsOneWidget,
    );
  });

  // covers: SC-07-14-08
  testWidgets('auditor opens a closed month and downloads its pack', (
    tester,
  ) async {
    final packs = _Repository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AuditorClosedPeriods(
            periods: _PeriodRepository(),
            packs: packs,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2026-02'), findsNothing);
    await tester.tap(find.text('2026-01'));
    await tester.pumpAndSettle();
    final download = find.text('Kapanış paketi v2 (PDF)');
    await tester.ensureVisible(download);
    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(packs.downloadedVersions, [2]);
  });

  // covers: SC-07-11-90
  testWidgets('the accountant can ask to reopen a closed month', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ClosedPeriodDetails(
              period: DuesPeriodItem(
                id: 'p1',
                siteId: 's1',
                periodName: '2026-01',
                dueDate: DateTime(2026),
                status: 'CLOSED',
              ),
              repository: _Repository(),
              accountant: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Yeniden açma iste'), findsOneWidget);
  });

  testWidgets('the closed month puts correction paths and reopen at the top', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ClosedPeriodDetails(
              period: DuesPeriodItem(
                id: 'p1',
                siteId: 's1',
                periodName: '2026-01',
                dueDate: DateTime(2026),
                status: 'CLOSED',
              ),
              repository: _Repository(),
              accountant: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final correction = find.byKey(const Key('closed_period_correction_paths'));
    final reopen = find.text('Yeniden açma iste');
    final record = find.textContaining('Kapanış kaydı · v2');
    expect(correction, findsOneWidget);
    expect(reopen, findsOneWidget);
    expect(
      tester.getTopLeft(correction).dy,
      lessThan(tester.getTopLeft(record).dy),
    );
    expect(
      tester.getTopLeft(reopen).dy,
      lessThan(tester.getTopLeft(record).dy),
    );
  });

  testWidgets('the closed month top actions fit a phone width', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ClosedPeriodDetails(
              period: DuesPeriodItem(
                id: 'p1',
                siteId: 's1',
                periodName: '2026-01',
                dueDate: DateTime(2026),
                status: 'CLOSED',
              ),
              repository: _Repository(),
              accountant: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Yeniden açma iste'), findsOneWidget);
    expect(find.text('Düzeltme yollarını gör'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // covers: SC-07-11-17
  testWidgets('auditor reads CR-1 guidance without opening a correction form', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AuditorClosedPeriods(
            periods: _PeriodRepository(),
            packs: _Repository(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auditor_period_p1')));
    await tester.pumpAndSettle();

    final correctionPaths = find.text('Düzeltme yollarını gör');
    await tester.ensureVisible(correctionPaths);
    await tester.tap(correctionPaths);
    await tester.pumpAndSettle();

    final creditNotePath = find.text(
      'Alacak dekontu veya iptal-yeniden düzenleme',
    );
    expect(creditNotePath, findsOneWidget);
    expect(
      find.textContaining('Bu ekrandan düzeltme talebi gönderemezsiniz.'),
      findsOneWidget,
    );
    await tester.tap(creditNotePath);
    await tester.pumpAndSettle();

    expect(creditNotePath, findsOneWidget);
    expect(find.text('Düzeltme Talebi Gönder'), findsNothing);
  });

  // covers: SC-07-12-80, SC-07-12-81
  testWidgets(
    'separates frozen and live amounts and displays version differences',
    (tester) async {
      final period = DuesPeriodItem(
        id: 'p1',
        siteId: 's1',
        periodName: '2026-01',
        dueDate: DateTime(2026),
        status: 'CLOSED',
        reviewStatus: 'REVIEWED',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ClosedPeriodPage(period: period, repository: _Repository()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kapanışta (sabit)'), findsOneWidget);
      // covers: SC-09-03-12
      expect(
        find.text('Kapanıştan sonra tahsil edilen (güncel)'),
        findsOneWidget,
      );
      expect(find.text('Tahsilat'), findsWidgets);
      expect(find.text('İncelendi'), findsOneWidget);
      final closedAt = DateFormat('dd.MM.yyyy HH:mm')
          .format(DateTime.utc(2026, 2).toLocal());
      expect(find.textContaining('Kapatan: B · $closedAt'), findsOneWidget);
      expect(find.textContaining('v1 farkı:'), findsOneWidget);
      expect(find.textContaining('v1 farkı: Tahakkuk ₺25,00'), findsOneWidget);
      expect(find.textContaining('Tahakkuk: ₺100,00'), findsOneWidget);
      expect(find.textContaining('Tahakkuk: ₺125,00'), findsWidgets);
      expect(find.text('₺7,00'), findsOneWidget);
    },
  );

  // covers: SC-07-14-18
  testWidgets('shows frozen and live figures in two labelled cards', (
    tester,
  ) async {
    final period = DuesPeriodItem(
      id: 'p1',
      siteId: 's1',
      periodName: '2026-01',
      dueDate: DateTime(2026),
      status: 'CLOSED',
      reviewStatus: 'REVIEWED',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ClosedPeriodPage(period: period, repository: _Repository()),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.text('Kapanışta (sabit)'),
        matching: find.byType(Card),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('Kapanıştan sonra tahsil edilen (güncel)'),
        matching: find.byType(Card),
      ),
      findsOneWidget,
    );
  });

  // covers: SC-07-14-06
  testWidgets('offers the closing pack of every closing record', (
    tester,
  ) async {
    final repository = _Repository();
    final period = DuesPeriodItem(
      id: 'p1',
      siteId: 's1',
      periodName: '2026-01',
      dueDate: DateTime(2026),
      status: 'CLOSED',
      reviewStatus: 'REVIEWED',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ClosedPeriodPage(period: period, repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Kapanış paketi v2 (PDF)'), findsOneWidget);
    final first = find.text('Kapanış paketi v1 (PDF)');
    await tester.ensureVisible(first);
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(repository.downloadedVersions, [1]);
  });

  // covers: SC-07-18-19
  testWidgets('a closed month shows the corrections waiting for a decision', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ClosedPeriodDetails(
              period: DuesPeriodItem(
                id: 'p',
                siteId: '1',
                periodName: 'Ekim 2026',
                dueDate: DateTime(2026, 10, 28),
                status: 'CLOSED',
              ),
              accountant: true,
              repository: _Repository(),
              accrualCorrectionRepository: _Corrections(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Onay bekleyen düzeltme: 1'), findsOneWidget);
    expect(find.textContaining(formatTry(Decimal.parse('100'))), findsWidgets);
  });

  // covers: #1854
  testWidgets(
    'collapses 3+ closed months to newest with pending badge and toggle',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 812));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AuditorClosedPeriods(
                    periods: _ManyClosedPeriodsRepository(),
                    packs: _Repository(),
                  ),
                  const SizedBox(height: 16),
                  const Text('Finans Masası sekmeleri'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Only the newest closed month is shown initially.
      expect(find.text('Mart 2026'), findsOneWidget);
      expect(find.text('Şubat 2026'), findsNothing);
      expect(find.text('Ocak 2026'), findsNothing);
      expect(find.text('Aralık 2025'), findsNothing);

      // Months needing attention (awaiting review + finding raised, not locked),
      // the visible one included, are counted in the header badge.
      expect(
        find.text(AppStrings.auditorClosedPeriodsPending(3)),
        findsOneWidget,
      );
      expect(
        find.text(AppStrings.auditorClosedPeriodsShowAll(4)),
        findsOneWidget,
      );

      // Content below (Finans Masası tabs) stays on screen on a 375x812 phone.
      final belowBottom = tester
          .getBottomLeft(find.text('Finans Masası sekmeleri'))
          .dy;
      expect(belowBottom, lessThan(812));

      // Expanding reveals all closed months.
      await tester.tap(find.byKey(const Key('auditor_closed_periods_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Mart 2026'), findsOneWidget);
      expect(find.text('Şubat 2026'), findsOneWidget);
      expect(find.text('Ocak 2026'), findsOneWidget);
      expect(find.text('Aralık 2025'), findsOneWidget);
      expect(
        find.text(AppStrings.auditorClosedPeriodsShowLess),
        findsOneWidget,
      );
      expect(
        find.text(AppStrings.auditorClosedPeriodsPending(3)),
        findsNothing,
      );

      // Collapsing hides older months again.
      final toggle = find.byKey(const Key('auditor_closed_periods_toggle'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Mart 2026'), findsOneWidget);
      expect(find.text('Şubat 2026'), findsNothing);
    },
  );

  testWidgets(
    'closed-month line shows frozen closing pack open amount, not live post-close late fees',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AuditorClosedPeriods(
              periods: _PeriodRepository(),
              packs: _FrozenVsLiveRepository(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Tahakkuk: ₺6.288,05 · Tahsilat: ₺5.470,80 · Açık: ₺817,25'),
        findsOneWidget,
      );
      expect(find.textContaining('842,67'), findsNothing);
    },
  );
}

class _FrozenVsLiveRepository extends _Repository {
  @override
  Future<List<PeriodSnapshot>> billingPeriodSnapshots(String periodId) async =>
      [
        PeriodSnapshot(
          version: 1,
          closedBy: 'A',
          closedAt: DateTime.utc(2026, 11, 30),
          accrued: Decimal.parse('6288.05'),
          collected: Decimal.parse('5470.80'),
          outstanding: Decimal.parse('817.25'),
          corrections: Decimal.zero,
        ),
      ];

  @override
  Future<DuesPeriodCollection> billingPeriodCollection(String periodId) async =>
      DuesPeriodCollection(
        periodId: periodId,
        accrued: Decimal.parse('6288.05'),
        collectedByClose: Decimal.parse('5470.80'),
        collectedAfterClose: Decimal.zero,
        lateFeesAfterClose: Decimal.zero,
        correctionsAfterClose: Decimal.zero,
        currentOutstanding: Decimal.parse('842.67'),
        unitsOwing: 1,
        collectedPercent: Decimal.parse('87.0'),
      );
}

class _ManyClosedPeriodsRepository extends _PeriodRepository {
  @override
  Future<List<DuesPeriodItem>> periods(String? siteId) async => [
    DuesPeriodItem(
      id: 'p-mar',
      siteId: '1',
      periodName: 'Mart 2026',
      dueDate: DateTime(2026, 3, 15),
      status: 'CLOSED',
      reviewStatus: 'AWAITING_REVIEW',
    ),
    DuesPeriodItem(
      id: 'p-feb',
      siteId: '1',
      periodName: 'Şubat 2026',
      dueDate: DateTime(2026, 2, 15),
      status: 'CLOSED',
      reviewStatus: 'AWAITING_REVIEW',
    ),
    DuesPeriodItem(
      id: 'p-jan',
      siteId: '1',
      periodName: 'Ocak 2026',
      dueDate: DateTime(2026, 1, 15),
      status: 'CLOSED',
      reviewStatus: 'FINDING_RAISED',
    ),
    DuesPeriodItem(
      id: 'p-dec',
      siteId: '1',
      periodName: 'Aralık 2025',
      dueDate: DateTime(2025, 12, 15),
      status: 'LOCKED',
      reviewStatus: 'AWAITING_REVIEW',
    ),
  ];
}

class _LockedInboxRepository extends _PeriodRepository {
  @override
  Future<List<DuesPeriodItem>> periods(String? siteId) async => [
    DuesPeriodItem(
      id: 'closed',
      siteId: '1',
      periodName: 'Aralık 2026',
      dueDate: DateTime(2026, 12, 15),
      status: 'CLOSED',
    ),
    DuesPeriodItem(
      id: 'locked',
      siteId: '1',
      periodName: 'Aralık 2027',
      dueDate: DateTime(2027, 12, 15),
      status: 'LOCKED',
    ),
  ];
}

class _Corrections implements AccrualCorrectionRepository {
  @override
  Future<List<AccrualCorrection>> listCorrections() async => [
    AccrualCorrection.fromJson({
      'id': 1,
      'period': 'Ekim 2026',
      'kind': 'CREDIT_NOTE',
      'amount': '100.00',
      'status': 'PENDING',
      'unit_label': 'A D:1',
    }),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
