import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/ui/components/manager_cockpit_view.dart';
import 'package:sitepulse/ui/components/registration_reject_reason_page.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dialogs/community_dialogs.dart';
import 'package:sitepulse/ui/design_system/sp_share.dart';
import 'package:sitepulse/ui/features/payments/views/payment_tracking_page.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_residents_repository.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';

class _AgingController extends DashboardController {
  _AgingController(this._report) : super(startAuthenticated: true);

  final DebtAgingReportDto _report;

  @override
  bool get isDebtAgingLoading => false;

  @override
  String? get debtAgingError => null;

  @override
  DebtAgingReportDto? get debtAgingReport => _report;
}

class _ReminderRepository implements PaymentsPhase3Repository {
  final List<({String unitId, String debtorType})> sent = [];
  final Set<String> failingUnits = {};

  /// When set, every reminder waits for this completer before returning.
  Completer<void>? gate;
  String status = 'SENT';

  @override
  Future<String> sendCollectionReminder(
    String unitId, {
    required String debtorType,
  }) async {
    sent.add((unitId: unitId, debtorType: debtorType));
    if (gate != null) await gate!.future;
    if (failingUnits.contains(unitId)) throw Exception('boom');
    return status;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoDirectory implements PersonDirectoryGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DebtAgingBracketDto _bracket(String unitId, String label, String type) =>
    DebtAgingBracketDto(
      unitId: unitId,
      unitLabel: label,
      residentName: 'Resident $label',
      debtorType: type,
      currentDue: Decimal.parse('100.00'),
      overdue1to30Days: Decimal.parse('200.00'),
      overdue31to60Days: Decimal.zero,
      overdue60PlusDays: Decimal.zero,
      accruedDelayPenalty: Decimal.parse('5.00'),
      totalOutstanding: Decimal.parse('305.00'),
    );

DebtAgingReportDto _report() => DebtAgingReportDto(
  asOfDate: DateTime(2026, 11, 19),
  totalCurrent: Decimal.parse('200.00'),
  total1to30Days: Decimal.parse('400.00'),
  total31to60Days: Decimal.zero,
  total60PlusDays: Decimal.zero,
  totalPenalty: Decimal.parse('10.00'),
  grandTotal: Decimal.parse('610.00'),
  brackets: [_bracket('u1', 'A-1', 'OWNER'), _bracket('u2', 'A-2', 'TENANT')],
);

Future<void> _pumpAging(
  WidgetTester tester,
  _ReminderRepository repository,
) async {
  await tester.binding.setSurfaceSize(const Size(1280, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: DebtAgingWidget(
            controller: _AgingController(_report()),
            isEmbedded: true,
            repository: repository,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('DebtAgingWidget reminders call the collections reminder endpoint', () {
    // covers: SC-02-04-11
    testWidgets('single reminder sends one request and confirms delivery', (
      tester,
    ) async {
      final repository = _ReminderRepository();
      await _pumpAging(tester, repository);

      await tester.tap(find.byKey(const Key('btn_remind_u2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_remind')));
      await tester.pumpAndSettle();

      expect(repository.sent, [(unitId: 'u2', debtorType: 'TENANT')]);
      expect(
        find.text('A-2 için ödeme hatırlatması gönderildi.'),
        findsOneWidget,
      );
    });

    // covers: SC-02-04-11
    testWidgets('single reminder that is blocked is not reported as sent', (
      tester,
    ) async {
      final repository = _ReminderRepository()..status = 'BLOCKED';
      await _pumpAging(tester, repository);

      await tester.tap(find.byKey(const Key('btn_remind_u1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_remind')));
      await tester.pumpAndSettle();

      expect(find.textContaining('gönderilemedi (BLOCKED)'), findsOneWidget);
      expect(find.textContaining('gönderildi.'), findsNothing);
    });

    // covers: SC-02-04-11
    testWidgets('single reminder failure shows an error, not a success', (
      tester,
    ) async {
      final repository = _ReminderRepository()..failingUnits.add('u1');
      await _pumpAging(tester, repository);

      await tester.tap(find.byKey(const Key('btn_remind_u1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_remind')));
      await tester.pumpAndSettle();

      expect(repository.sent, hasLength(1));
      expect(find.textContaining('hatırlatması gönderildi'), findsNothing);
    });

    // covers: SC-02-04-11
    testWidgets('declining the confirmation sends nothing', (tester) async {
      final repository = _ReminderRepository();
      await _pumpAging(tester, repository);

      await tester.tap(find.byKey(const Key('btn_remind_u1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_cancel')));
      await tester.pumpAndSettle();

      expect(repository.sent, isEmpty);
    });

    // covers: SC-02-04-11
    testWidgets('batch reminder sends one request per debtor unit', (
      tester,
    ) async {
      final repository = _ReminderRepository();
      await _pumpAging(tester, repository);

      await tester.tap(find.byKey(const Key('btn_remind_batch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_remind_batch')));
      await tester.pumpAndSettle();

      expect(repository.sent, [
        (unitId: 'u1', debtorType: 'OWNER'),
        (unitId: 'u2', debtorType: 'TENANT'),
      ]);
      expect(
        find.textContaining('Tüm borçlu daireler için ödeme hatırlatmaları'),
        findsOneWidget,
      );
    });

    // covers: SC-02-04-11
    testWidgets('a second batch tap while sending sends no extra requests', (
      tester,
    ) async {
      final repository = _ReminderRepository()..gate = Completer<void>();
      await _pumpAging(tester, repository);

      await tester.tap(find.byKey(const Key('btn_remind_batch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_remind_batch')));
      await tester.pump();
      await tester.pump();

      expect(repository.sent, hasLength(1));
      expect(find.byKey(const Key('remind_batch_progress')), findsOneWidget);
      final button = tester.widget<TextButton>(
        find.byKey(const Key('btn_remind_batch')),
      );
      expect(button.onPressed, isNull);

      await tester.tap(
        find.byKey(const Key('btn_remind_batch')),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Toplu Ödeme Hatırlatması'), findsNothing);

      repository.gate!.complete();
      await tester.pumpAndSettle();

      expect(repository.sent, hasLength(2));
      expect(find.byKey(const Key('remind_batch_progress')), findsNothing);
    });

    // covers: SC-11-15-11
    testWidgets('batch reminder counts repeats of today separately', (
      tester,
    ) async {
      final repository = _ReminderRepository()..status = 'ALREADY_SENT';
      await _pumpAging(tester, repository);

      await tester.tap(find.byKey(const Key('btn_remind_batch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_remind_batch')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          '2 daireye bugün zaten gönderilmişti.',
        ),
        findsOneWidget,
      );
    });

    // covers: SC-02-04-11
    testWidgets('batch reminder reports partial failures', (tester) async {
      final repository = _ReminderRepository()..failingUnits.add('u2');
      await _pumpAging(tester, repository);

      await tester.tap(find.byKey(const Key('btn_remind_batch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_remind_batch')));
      await tester.pumpAndSettle();

      expect(repository.sent, hasLength(2));
      expect(
        find.text('1 hatırlatma gönderildi, 1 daire için gönderilemedi.'),
        findsOneWidget,
      );
    });
  });

  // covers: SC-08-07-11
  testWidgets(
    'a refused tenant approval shows guidance and keeps the request',
    (tester) async {
      var approvalAttempts = 0;
      final response = Completer<http.Response>();
      final repository = ApiResidentsRepository(
        client: SitePulseApiClient(
          baseUrlOverride: 'https://sitepulse.test',
          transport: MockClient((request) async {
            // The confirmation reads the directory before approving.
            if (request.method == 'GET') return http.Response('[]', 200);
            expect(request.method, 'POST');
            expect(request.url.path, '/api/v1/registration/approve/request-1');
            approvalAttempts++;
            return response.future;
          }),
        ),
        personDirectory: _NoDirectory(),
      );
      final controller = DashboardController(residentsRepository: repository)
        ..setPendingRegistrationsForTesting([
          RegistrationRequestItem(
            id: 'request-1',
            block: 'A',
            unitNo: 2,
            floor: 1,
            fullName: 'Katherine Johnson',
            email: 'katherine@example.com',
            phone: '555-0100',
            isResident: true,
            duesAmount: Decimal.zero,
            timeAgoStr: 'just now',
          ),
        ]);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ManagerCockpitView(
                controller: controller,
                onAddResidentTap: () {},
              ),
            ),
          ),
        ),
      );
      final approve = find.text('Onayla & Şifre Üret');
      await tester.ensureVisible(approve);
      await tester.tap(approve);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn_confirm_tenant_approval')));
      await tester.pumpAndSettle();
      final button = tester.widget<ElevatedButton>(find.widgetWithText(
        ElevatedButton, 'Onayla & Şifre Üret',
      ));
      expect(button.onPressed, isNull);
      await tester.tap(approve, warnIfMissed: false);
      expect(approvalAttempts, 1);
      response.complete(http.Response(
        jsonEncode({
          'error': {
            'code': 'REGISTRATION_OWNER_REQUIRED',
            'message': 'Register an owner before approving the application',
          },
        }),
        409,
      ));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ElevatedButton>(find.widgetWithText(
          ElevatedButton, 'Onayla & Şifre Üret',
        )).onPressed,
        isNotNull,
      );

      expect(approvalAttempts, 1);
      expect(
        find.textContaining('Bilgiler doğruysa önce maliki kaydedin.'),
        findsOneWidget,
      );
      expect(approve, findsOneWidget);
      expect(controller.pendingRegistrations.single.id, 'request-1');
      expect(controller.approvalSuccessInfo, isNull);
    },
  );

  group('registration rejection reason', () {
    // covers: SC-04-06-02
    testWidgets('the reason page returns the trimmed reason', (tester) async {
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showSpPage<String>(
                context: context,
                builder: (_) => const RegistrationRejectReasonPage(
                  requestId: 'r1',
                  applicantName: 'Ayşe Kaya',
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('reject_reason_input_r1')),
        '  Daire bu siteye ait değil  ',
      );
      await tester.tap(find.byKey(const Key('reject_reason_confirm_r1')));
      await tester.pumpAndSettle();

      expect(result, 'Daire bu siteye ait değil');
    });

    // covers: SC-04-06-02
    testWidgets('the reason limit counts runes like the backend', (
      tester,
    ) async {
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showSpPage<String>(
                context: context,
                builder: (_) => const RegistrationRejectReasonPage(
                  requestId: 'r1',
                  applicantName: 'Ayşe Kaya',
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // Family emoji: one grapheme cluster, 7 Unicode scalar values.
      const family = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}';
      await tester.enterText(
        find.byKey(const Key('reject_reason_input_r1')),
        family * 100,
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('reject_reason_confirm_r1')));
      await tester.pumpAndSettle();

      expect(result!.runes.length, kRegistrationRejectReasonMaxLength);
    });

    // covers: SC-04-06-02
    testWidgets('the reason is optional and cancel returns nothing', (
      tester,
    ) async {
      String? result = 'unset';
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showSpPage<String>(
                context: context,
                builder: (_) => const RegistrationRejectReasonPage(
                  requestId: 'r1',
                  applicantName: 'Ayşe Kaya',
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reject_reason_confirm_r1')));
      await tester.pumpAndSettle();
      expect(result, '');

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      expect(result, isNull);
    });

    // covers: SC-04-06-02
    test('the API repository posts the reason as JSON', () async {
      late http.Request captured;
      final repository = ApiResidentsRepository(
        client: SitePulseApiClient(
          baseUrlOverride: 'https://sitepulse.test',
          transport: MockClient((request) async {
            captured = request;
            return http.Response('{}', 200);
          }),
        ),
        personDirectory: _NoDirectory(),
      );

      expect(
        await repository.rejectRegistration('r1', reason: ' Not ours '),
        isTrue,
      );
      expect(captured.url.path, '/api/v1/registration/reject/r1');
      expect(jsonDecode(captured.body), {'reason': 'Not ours'});

      await repository.rejectRegistration('r2');
      expect(captured.url.path, '/api/v1/registration/reject/r2');
      expect(captured.body, isEmpty);
    });
  });

  group('invite dialog WhatsApp share', () {
    // covers: SC-04-02-03
    testWidgets('opens a wa.me link carrying the invitation URL', (
      tester,
    ) async {
      final launched = <Uri>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showInviteDialog(
                context,
                const UnitInviteInfo(
                  inviteUrl: 'https://sitepulse.test/invite?t=abc',
                  token: 'abc',
                  unitLabel: 'A-1',
                  expiresAtStr: '7 gün',
                  securityNotice: 'Linki yalnızca sakinle paylaşın.',
                ),
                launcher: (uri) async {
                  launched.add(uri);
                  return true;
                },
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('btn_copy_invite_link')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_share_invite_whatsapp')));
      await tester.pumpAndSettle();

      expect(launched, hasLength(1));
      expect(launched.single.host, 'wa.me');
      expect(
        launched.single.queryParameters['text'],
        contains('https://sitepulse.test/invite?t=abc'),
      );
    });

    // covers: SC-04-02-03
    testWidgets('a launcher failure shows an error toast', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => spShareViaWhatsApp(
                  context,
                  'x',
                  launcher: (_) async => false,
                ),
                child: const Text('share'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('share'));
      await tester.pumpAndSettle();
      expect(find.textContaining('WhatsApp açılamadı'), findsOneWidget);
    });
  });
}
