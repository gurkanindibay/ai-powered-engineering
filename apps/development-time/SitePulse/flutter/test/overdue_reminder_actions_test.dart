@Tags(['finance', 'core'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/dues/batch_reminder_dialog.dart';
import 'package:sitepulse/ui/components/dues/dues_flats_section.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _FakeReminderRepo implements PaymentsPhase3Repository {
  final List<String> sentUnits = [];
  final List<String> sentRoles = [];
  String nextStatus = 'SENT';
  Object? nextError;

  @override
  Future<String> sendCollectionReminder(
    String unitId, {
    required String debtorType,
  }) async {
    sentUnits.add(unitId);
    sentRoles.add(debtorType);
    final err = nextError;
    if (err != null) throw err;
    return nextStatus;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DebtAgingBracketDto _bracket(String unitId, String label, String amount) =>
    DebtAgingBracketDto(
      unitId: unitId,
      unitLabel: label,
      residentName: 'Resident $label',
      debtorType: 'OWNER',
      currentDue: Decimal.zero,
      overdue1to30Days: Decimal.parse(amount),
      overdue31to60Days: Decimal.zero,
      overdue60PlusDays: Decimal.zero,
      accruedDelayPenalty: Decimal.zero,
      totalOutstanding: Decimal.parse(amount),
    );

FlatPaymentStatus _flat({
  required String id,
  required String block,
  required int unitNo,
  required int daysOverdue,
  required bool isPaid,
  required String amountDue,
  List<String> overdueDebtorTypes = const [],
}) => FlatPaymentStatus(
  id: id,
  block: block,
  unitNo: unitNo,
  residentName: 'Sakin $unitNo',
  amountDue: Decimal.parse(amountDue),
  billedAmount: Decimal.parse(amountDue),
  collectedAmount: isPaid ? Decimal.parse(amountDue) : Decimal.zero,
  daysOverdue: daysOverdue,
  isPaid: isPaid,
  overdueDebtorTypes: overdueDebtorTypes,
);

void main() {
  // covers: SC-02-04-12
  testWidgets(
    'BatchReminderConfirmDialog lists every flat, amount, total, and channel',
    (tester) async {
      bool? confirmed;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  confirmed = await showBatchReminderConfirmDialog(
                    context,
                    brackets: [
                      _bracket('u1', 'A-1', '1200.00'),
                      _bracket('u2', 'B-4', '800.00'),
                    ],
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.batchReminderTitle), findsOneWidget);
      expect(
        find.text(AppStrings.reminderChannelSummary(AppStrings.reminderChannelEmail)),
        findsOneWidget,
      );
      expect(find.text('A-1'), findsOneWidget);
      expect(find.text('Resident A-1'), findsOneWidget);
      expect(find.text('B-4'), findsOneWidget);
      expect(find.text('Resident B-4'), findsOneWidget);
      expect(find.textContaining('2.000,00'), findsOneWidget);
      expect(find.textContaining('1.200,00'), findsOneWidget);
      expect(find.textContaining('800,00'), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_confirm_remind_batch')));
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);
    },
  );

  testWidgets(
    'BatchReminderConfirmDialog keeps footer buttons centered within body width on desktop',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showBatchReminderConfirmDialog(
                  context,
                  brackets: [_bracket('u1', 'A-1', '1200.00')],
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final cancelRect = tester.getRect(find.text(AppStrings.cancelLabel).first);
      final confirmRect = tester.getRect(
        find.byKey(const Key('btn_confirm_remind_batch')),
      );
      expect(cancelRect.left, greaterThanOrEqualTo(320));
      expect(confirmRect.right, lessThanOrEqualTo(960));
    },
  );

  testWidgets(
    'DuesFlatsSection offers reminder only on overdue rows and sends after confirm',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = DashboardController();
      final repo = _FakeReminderRepo();
      final overdue = _flat(
        id: 'u-late',
        block: 'A Blok',
        unitNo: 1,
        daysOverdue: 12,
        isPaid: false,
        amountDue: '1500.00',
      );
      final current = _flat(
        id: 'u-current',
        block: 'A Blok',
        unitNo: 2,
        daysOverdue: 0,
        isPaid: false,
        amountDue: '1500.00',
      );
      final paid = _flat(
        id: 'u-paid',
        block: 'A Blok',
        unitNo: 3,
        daysOverdue: 0,
        isPaid: true,
        amountDue: '1500.00',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DuesFlatsSection(
                controller: controller,
                flats: [overdue, current, paid],
                searchController: TextEditingController(),
                query: '',
                onQueryChanged: (_) {},
                onChanged: () {},
                reminderRepository: repo,
              ),
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('dues_remind_u-late')), findsOneWidget);
      expect(find.byKey(const Key('dues_remind_u-current')), findsNothing);
      expect(find.byKey(const Key('dues_remind_u-paid')), findsNothing);

      await tester.tap(find.text(AppStrings.reminderActionLabel));
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.singleReminderTitle), findsOneWidget);
      expect(find.textContaining(AppStrings.reminderChannelEmail), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_confirm_remind_u-late')));
      await tester.pumpAndSettle();

      expect(repo.sentUnits, ['u-late']);
      expect(
        find.textContaining('ödeme hatırlatması gönderildi'),
        findsOneWidget,
      );
    },
  );

  // covers: SC-02-04-16
  testWidgets('a flat with only older debt can be reminded and collected', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DuesFlatsSection(
              controller: DashboardController(),
              flats: [
                FlatPaymentStatus(
                  id: 'u-old',
                  block: 'A Blok',
                  unitNo: 3,
                  residentName: 'Sakin 3',
                  amountDue: Decimal.zero,
                  olderDebt: Decimal.parse('1675.00'),
                  daysOverdue: 0,
                  isPaid: true,
                ),
              ],
              searchController: TextEditingController(),
              query: '',
              onQueryChanged: (_) {},
              onChanged: () {},
              reminderRepository: _FakeReminderRepo(),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('dues_remind_u-old')), findsOneWidget);
    expect(find.byKey(const Key('dues_collect_u-old')), findsOneWidget);
    expect(find.text('ESKİ BORÇ VAR'), findsOneWidget);
  });

  // covers: SC-02-04-15
  testWidgets('a row reminder targets the tenant who owes the debt', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _FakeReminderRepo();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DuesFlatsSection(
              controller: DashboardController(),
              flats: [
                _flat(
                  id: 'u-late',
                  block: 'A Blok',
                  unitNo: 2,
                  daysOverdue: 9,
                  isPaid: false,
                  amountDue: '1522.50',
                  overdueDebtorTypes: const ['TENANT'],
                ),
              ],
              searchController: TextEditingController(),
              query: '',
              onQueryChanged: (_) {},
              onChanged: () {},
              reminderRepository: repo,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text(AppStrings.reminderActionLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_confirm_remind_u-late')));
    await tester.pumpAndSettle();

    expect(repo.sentRoles, ['TENANT']);
  });

  for (final scenario in [
    (
      name: 'ALREADY_SENT shows already-sent info toast',
      status: 'ALREADY_SENT',
      error: null as Object?,
      expectedText: AppStrings.reminderAlreadySentToday,
    ),
    (
      name: 'non-success status shows warning toast',
      status: 'SKIPPED',
      error: null as Object?,
      expectedText: 'hatırlatma gönderilemedi (SKIPPED)',
    ),
    (
      name: 'thrown error shows error toast',
      status: 'SENT',
      error: Exception('gateway offline') as Object?,
      expectedText: AppStrings.unknownErrorMessage,
    ),
  ]) {
    testWidgets('DuesFlatsSection row reminder: ${scenario.name}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = DashboardController();
      final repo = _FakeReminderRepo()
        ..nextStatus = scenario.status
        ..nextError = scenario.error;
      final overdue = _flat(
        id: 'u-late',
        block: 'A Blok',
        unitNo: 1,
        daysOverdue: 12,
        isPaid: false,
        amountDue: '1500.00',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DuesFlatsSection(
                controller: controller,
                flats: [overdue],
                searchController: TextEditingController(),
                query: '',
                onQueryChanged: (_) {},
                onChanged: () {},
                reminderRepository: repo,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text(AppStrings.reminderActionLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_remind_u-late')));
      await tester.pumpAndSettle();

      expect(repo.sentUnits, ['u-late']);
      expect(find.textContaining(scenario.expectedText), findsOneWidget);
    });
  }
}
