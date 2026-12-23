@Tags(['residents', 'ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/components/manager_cockpit_view.dart';
import 'package:sitepulse/ui/components/submission_age.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dialogs/community_dialogs.dart';
import 'package:sitepulse/ui/features/registration/views/public_registration_screen.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/public_registration_models.dart';
import 'package:sitepulse_domain/domain/repositories/public_registration_repository.dart';

class _PreviewRepository implements PublicRegistrationRepository {
  _PreviewRepository({this.error});

  final Object? error;

  @override
  Future<InvitationPreview> checkInvitation(
    PublicRegistrationRouteTarget target,
  ) async {
    final failure = error;
    if (failure != null) throw failure;
    return const InvitationPreview(siteName: 'Begonya Sitesi');
  }

  @override
  Future<PendingSelfRegistrationResult> submitSiteRegistration(
    SiteSelfRegistrationRequest request,
  ) => throw UnimplementedError();

  @override
  Future<UnitResidentRegistrationResult> registerUnitResident(
    UnitResidentRegistrationRequest request,
  ) => throw UnimplementedError();
}

const _tokenField = Key('public_registration_token_field');

Future<void> _openForm(
  WidgetTester tester, {
  String token = 'SP-INV-TEST',
  Object? error,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: PublicRegistrationScreen(
        target: PublicRegistrationRouteTarget(
          siteSlug: 'begonya-sitesi',
          token: token,
        ),
        repository: _PreviewRepository(error: error),
        onDone: () {},
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('applicant form', () {
    // covers: SC-04-03-10
    testWidgets('names the site and hides the invite code', (tester) async {
      await _openForm(tester);

      expect(find.textContaining('Site: Begonya Sitesi'), findsOneWidget);
      expect(find.textContaining('begonya-sitesi'), findsNothing);
      expect(find.byKey(_tokenField), findsNothing);
    });

    // covers: SC-04-03-10
    testWidgets('asks for the code only when the link has none', (
      tester,
    ) async {
      await _openForm(tester, token: '');

      expect(find.byKey(_tokenField), findsOneWidget);
    });

    // covers: SC-04-03-09
    testWidgets('reports a dead link on opening', (tester) async {
      await _openForm(
        tester,
        error: const ApiException(
          message: 'Invitation token has expired.',
          statusCode: 400,
          code: 'INVALID_INVITATION',
        ),
      );

      expect(
        find.byKey(const Key('public_registration_invalid_token')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('public_registration_submit_button')),
        findsNothing,
      );
    });

    // covers: SC-04-03-09
    testWidgets('keeps the form when the check itself fails', (tester) async {
      await _openForm(tester, error: StateError('offline'));

      expect(
        find.byKey(const Key('public_registration_submit_button')),
        findsOneWidget,
      );
    });
  });

  // covers: SC-04-04-06
  test('submission age replaces the raw timestamp', () {
    final now = DateTime.utc(2026, 12, 22, 20);
    String age(Duration before) =>
        submissionAge(now.subtract(before).toIso8601String(), now: now);

    expect(age(const Duration(seconds: 20)), 'Az önce');
    expect(age(const Duration(minutes: 5)), '5 dk önce');
    expect(age(const Duration(hours: 3)), '3 saat önce');
    expect(age(const Duration(days: 2)), '2 gün önce');
    expect(submissionAge('15 dk önce', now: now), '15 dk önce');
  });

  // covers: SC-04-06-03
  testWidgets('rejecting an application is confirmed', (tester) async {
    final controller = DashboardController(isTestMode: true)
      ..setPendingRegistrationsForTesting([
        RegistrationRequestItem(
          id: 'r1',
          block: 'A',
          unitNo: 2,
          floor: 1,
          fullName: 'Ayşe Kaya',
          email: 'ayse@example.com',
          phone: '555-0100',
          isResident: true,
          duesAmount: Decimal.zero,
          timeAgoStr: '2 dk önce',
        ),
      ]);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => ManagerCockpitView(
                controller: controller,
                onAddResidentTap: () {},
              ),
            ),
          ),
        ),
      ),
    );

    await tester.ensureVisible(find.text('Reddet'));
    await tester.tap(find.text('Reddet'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reject_reason_confirm_r1')));
    await tester.pumpAndSettle();

    expect(find.text('Başvuru reddedildi.'), findsOneWidget);
  });

  // covers: SC-04-02-06
  testWidgets('a long subtitle wraps on a phone without overflowing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const subtitle = 'Kapsam: Begonya Sitesi • Geçerlilik: 30.12.2026';
    await tester.pumpWidget(
      const MaterialApp(
        home: AppFullscreenPage(
          title: 'Site Sakinlerini Davet Et',
          subtitle: subtitle,
          subtitleMaxLines: 2,
          child: SizedBox.shrink(),
        ),
      ),
    );

    expect(tester.widget<Text>(find.text(subtitle)).maxLines, 2);
    expect(tester.takeException(), isNull);
  });

  // covers: SC-04-03-12
  testWidgets('the optional floor hint is not cut off in the label', (
    tester,
  ) async {
    await _openForm(tester);

    expect(find.text('Kat'), findsOneWidget);
    expect(find.text('İsteğe bağlı'), findsOneWidget);
  });

  // covers: SC-04-02-04, SC-04-02-05
  testWidgets('copying keeps the sheet open for WhatsApp sharing', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final launched = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showInviteDialog(
                context,
                const UnitInviteInfo(
                  inviteUrl: 'https://sitepulse.test/invite?t=abc',
                  token: 'abc',
                  unitLabel: 'Begonya Sitesi',
                  siteName: 'Begonya Sitesi',
                  expiresAtStr: 'Geçerlilik: 30.12.2026',
                  securityNotice: 'notice',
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
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_copy_invite_link')));
    await tester.pumpAndSettle();
    expect(find.text('Davet linki kopyalandı!'), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn_share_invite_whatsapp')));
    await tester.pumpAndSettle();
    expect(
      launched.single.queryParameters['text'],
      'Begonya Sitesi için SitePulse davet bağlantınız '
      '(Geçerlilik: 30.12.2026): https://sitepulse.test/invite?t=abc',
    );
  });
}
