@Tags(['auth', 'residents', 'ui'])
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/main.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/registration/views/public_registration_screen.dart';
import 'package:sitepulse/ui/navigation/app_router.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_public_registration_repository.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/public_registration_models.dart';
import 'package:sitepulse_domain/domain/repositories/public_registration_repository.dart';

class _SpyPublicRegistrationRepository implements PublicRegistrationRepository {
  SiteSelfRegistrationRequest? lastSiteRequest;
  UnitResidentRegistrationRequest? lastUnitRequest;
  Object? siteError;
  Object? unitError;
  int siteCalls = 0;
  int unitCalls = 0;

  Object? checkError;
  InvitationPreview? previewResult;

  @override
  Future<InvitationPreview> checkInvitation(
    PublicRegistrationRouteTarget target,
  ) async {
    final err = checkError;
    if (err != null) throw err;
    return previewResult ?? const InvitationPreview(siteName: 'Begonya Sitesi');
  }

  @override
  Future<PendingSelfRegistrationResult> submitSiteRegistration(
    SiteSelfRegistrationRequest request,
  ) async {
    siteCalls++;
    lastSiteRequest = request;
    final err = siteError;
    if (err != null) throw err;
    return PendingSelfRegistrationResult(
      requestId: 'req-77',
      siteId: '1',
      block: request.block,
      unitNo: request.unitNo,
      floor: request.floor,
      fullName: request.fullName,
      email: request.email,
      phone: request.phone,
      isResident: request.isResident,
      status: 'PENDING',
      submittedAt: DateTime.utc(2026, 12, 19),
    );
  }

  @override
  Future<UnitResidentRegistrationResult> registerUnitResident(
    UnitResidentRegistrationRequest request,
  ) async {
    unitCalls++;
    lastUnitRequest = request;
    final err = unitError;
    if (err != null) throw err;
    return UnitResidentRegistrationResult(
      residentId: 'res-88',
      fullName: request.fullName,
      email: request.email,
      phone: request.phone,
      unitId: 'd-14',
      role: 'HOME_RESIDENT',
      temporaryPassword: 'SP-TEMP-2026',
      permissionScope: 'UNIT_ONLY (d-14)',
      createdAt: DateTime.utc(2026, 12, 19),
    );
  }
}

void main() {
  Widget buildScreen(
    PublicRegistrationRouteTarget target,
    PublicRegistrationRepository repo, {
    VoidCallback? onDone,
  }) {
    return MaterialApp(
      home: PublicRegistrationScreen(
        target: target,
        repository: repo,
        onDone: onDone ?? () {},
      ),
    );
  }

  // covers: SC-04-03-19
  testWidgets('site registration presents mutually exclusive radio choices', (tester) async {
    await tester.pumpWidget(buildScreen(
      const PublicRegistrationRouteTarget(siteSlug: 'site', token: 'token'),
      _SpyPublicRegistrationRepository(),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(RadioGroup<RegistrationOccupancyRole>), findsOneWidget);
    expect(find.byType(RadioListTile<RegistrationOccupancyRole>), findsNWidgets(2));
    await tester.tap(find.byKey(const Key('public_registration_role_resident')));
    await tester.pumpAndSettle();
    final group = tester.widget<RadioGroup<RegistrationOccupancyRole>>(
      find.byType(RadioGroup<RegistrationOccupancyRole>),
    );
    expect(group.groupValue, RegistrationOccupancyRole.resident);
  });

  group('PublicRegistrationScreen & AppRouterDelegate public routes', () {
    // covers: SC-04-03-01, SC-04-03-02
    testWidgets(
      'unauthenticated user navigates to /join/{slug}?token=... and submits pending application',
      (tester) async {
        final controller = DashboardController(
          startAuthenticated: false,
          isTestMode: true,
        );
        addTearDown(controller.dispose);
        final repo = _SpyPublicRegistrationRepository();
        final delegate = AppRouterDelegate(
          controller,
          publicRegistrationRepository: repo,
        );
        addTearDown(delegate.dispose);

        await tester.pumpWidget(
          MaterialApp.router(
            routerDelegate: delegate,
            routeInformationParser: const AppRouteParser(),
            routeInformationProvider: PlatformRouteInformationProvider(
              initialRouteInformation: RouteInformation(
                uri: Uri.parse('/join/begonya-sitesi?token=SP-INV-TEST'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(PublicRegistrationScreen), findsOneWidget);

        expect(
          delegate.currentConfiguration.toString(),
          '/join/begonya-sitesi?token=SP-INV-TEST',
        );

        await tester.enterText(
          find.byKey(const Key('public_registration_block_field')),
          'B Blok',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_unit_no_field')),
          '18',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_floor_field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_full_name_field')),
          'Kerem Yılmaz',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_email_field')),
          'kerem.yilmaz@gmail.com',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_phone_field')),
          '0532 123 45 67',
        );

        // Toggle occupancy role to resident and back to owner to verify selection.
        await tester.ensureVisible(
          find.byKey(const Key('public_registration_role_resident')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('public_registration_role_resident')),
        );
        await tester.pump();
        await tester.ensureVisible(
          find.byKey(const Key('public_registration_role_owner')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('public_registration_role_owner')),
        );
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pumpAndSettle();

        expect(repo.siteCalls, 1);
        expect(repo.lastSiteRequest?.siteSlug, 'begonya-sitesi');
        expect(repo.lastSiteRequest?.token, 'SP-INV-TEST');
        expect(repo.lastSiteRequest?.block, 'B Blok');
        expect(repo.lastSiteRequest?.unitNo, 18);
        expect(repo.lastSiteRequest?.floor, 4);
        expect(repo.lastSiteRequest?.isResident, isFalse);

        expect(
          find.byKey(const Key('public_registration_pending_success')),
          findsOneWidget,
        );
        expect(find.text('Başvurunuz Alındı'), findsOneWidget);
        expect(find.text('Onay Bekliyor'), findsOneWidget);
        expect(find.textContaining('req-77'), findsOneWidget);
        // covers: SC-04-03-13
        expect(
          find.textContaining('Sonucu size site yöneticiniz iletir'),
          findsOneWidget,
        );
        expect(find.textContaining('başvuru numaranızla'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('public_registration_done_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(PublicRegistrationScreen), findsNothing);
        expect(delegate.currentConfiguration.path, '/login');
      },
    );

    // covers: SC-04-03-04
    testWidgets(
      'blocks invalid unit, email, phone, and empty token before sending request',
      (tester) async {
        final repo = _SpyPublicRegistrationRepository();
        await tester.pumpWidget(
          buildScreen(
            const PublicRegistrationRouteTarget(
              siteSlug: 'begonya-sitesi',
              token: '',
            ),
            repo,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('public_registration_missing_token_notice')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('public_registration_unit_no_field')),
          '0',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_email_field')),
          'not-an-email',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_phone_field')),
          '123',
        );

        await tester.ensureVisible(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pumpAndSettle();

        expect(repo.siteCalls, 0);
        expect(find.text('Davet kodu gerekli.'), findsOneWidget);
        expect(find.text('Blok bilgisi gerekli.'), findsOneWidget);
        expect(find.text('Geçerli bir daire numarası girin.'), findsOneWidget);
        expect(find.text('Ad soyad gerekli.'), findsOneWidget);
        expect(find.textContaining('Geçerli bir e-posta'), findsOneWidget);
        expect(find.textContaining('Geçerli bir cep telefonu'), findsOneWidget);
      },
    );

    // covers: SC-04-03-18
    testWidgets('field errors clear while correcting a submitted application', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _SpyPublicRegistrationRepository();
      await tester.pumpWidget(
        buildScreen(
          const PublicRegistrationRouteTarget(siteSlug: 'site', token: 'token'),
          repo,
        ),
      );
      await tester.pumpAndSettle();
      final submit = find.byKey(const Key('public_registration_submit_button'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Blok bilgisi gerekli.'), findsOneWidget);
      expect(find.text('Daire numarası gerekli.'), findsOneWidget);
      expect(find.text('Ad soyad gerekli.'), findsOneWidget);
      expect(find.text('E-posta adresi gerekli.'), findsOneWidget);
      expect(find.text('Telefon numarası gerekli.'), findsOneWidget);
      expect(repo.siteCalls, 0);

      await tester.enterText(
        find.byKey(const Key('public_registration_block_field')),
        'B Blok',
      );
      await tester.enterText(
        find.byKey(const Key('public_registration_unit_no_field')),
        '18',
      );
      await tester.enterText(
        find.byKey(const Key('public_registration_full_name_field')),
        'Kerem Yılmaz',
      );
      await tester.enterText(
        find.byKey(const Key('public_registration_email_field')),
        'invalid',
      );
      await tester.pumpAndSettle();
      expect(find.text('Blok bilgisi gerekli.'), findsNothing);
      expect(find.text('Daire numarası gerekli.'), findsNothing);
      expect(find.text('Ad soyad gerekli.'), findsNothing);
      expect(find.text('E-posta adresi gerekli.'), findsNothing);
      expect(find.textContaining('Geçerli bir e-posta adresi'), findsOneWidget);
      expect(find.text('Telefon numarası gerekli.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('public_registration_email_field')),
        'kerem@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('public_registration_phone_field')),
        '0532 123 45 67',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Geçerli bir e-posta adresi'), findsNothing);
      expect(find.text('Telefon numarası gerekli.'), findsNothing);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(repo.siteCalls, 1);
    });

    testWidgets('validation errors mentioning invalid invitation stay inline', (
      tester,
    ) async {
      final repo = _SpyPublicRegistrationRepository()
        ..unitError = const ApiException(
          statusCode: 400,
          code: 'VALIDATION_FAILED',
          message: 'Invitation token is required.',
        );
      await tester.pumpWidget(
        buildScreen(
          const PublicRegistrationRouteTarget(
            siteSlug: 'site',
            unitId: 'unit',
            token: 'token',
            isUnitPath: true,
          ),
          repo,
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('public_registration_full_name_field')),
        'Zeynep Yılmaz',
      );
      await tester.enterText(
        find.byKey(const Key('public_registration_email_field')),
        'zeynep@example.com',
      );
      await tester.ensureVisible(
        find.byKey(const Key('public_registration_submit_button')),
      );
      await tester.tap(
        find.byKey(const Key('public_registration_submit_button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('public_registration_error_banner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('public_registration_invalid_token')),
        findsNothing,
      );
    });

    // covers: SC-04-03-03
    testWidgets(
      'shows invalid/expired token state when backend rejects invite token and supports incomplete links',
      (tester) async {
        final repo = _SpyPublicRegistrationRepository()
          ..unitError = const ApiException(
            statusCode: 400,
            code: 'INVALID_INVITATION',
            message: 'Invitation token is invalid or has already been used.',
          );

        await tester.pumpWidget(
          buildScreen(
            const PublicRegistrationRouteTarget(
              siteSlug: 'begonya-sitesi',
              unitId: 'd-14',
              token: 'SP-HANE-EXPIRED',
              isUnitPath: true,
            ),
            repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('public_registration_full_name_field')),
          'Zeynep Yılmaz',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_email_field')),
          'zeynep@example.com',
        );
        await tester.ensureVisible(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pumpAndSettle();

        expect(repo.unitCalls, 1);
        expect(
          find.byKey(const Key('public_registration_invalid_token')),
          findsOneWidget,
        );
        expect(
          find.text('Davet Bağlantısı Geçersiz veya Süresi Dolmuş'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('public_registration_retry_button')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const Key('public_registration_retry_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('public_registration_submit_button')),
          findsOneWidget,
        );

        // Incomplete link without siteSlug starts in invalidToken without retry button.
        await tester.pumpWidget(
          buildScreen(
            const PublicRegistrationRouteTarget(siteSlug: '', token: ''),
            repo,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('public_registration_invalid_token')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('public_registration_retry_button')),
          findsNothing,
        );
      },
    );

    // covers: SC-04-03-05
    testWidgets(
      'completes unit-scoped co-resident registration via /join/{slug}/units/{unitId}?token=...',
      (tester) async {
        final controller = DashboardController(
          startAuthenticated: false,
          isTestMode: true,
        );
        addTearDown(controller.dispose);
        final repo = _SpyPublicRegistrationRepository()
          ..previewResult = const InvitationPreview(
            siteName: 'Begonya Sitesi',
            unitLabel: 'A Blok D:1',
          );
        final delegate = AppRouterDelegate(
          controller,
          publicRegistrationRepository: repo,
        );
        addTearDown(delegate.dispose);

        await tester.pumpWidget(
          MaterialApp.router(
            routerDelegate: delegate,
            routeInformationParser: const AppRouteParser(),
            routeInformationProvider: PlatformRouteInformationProvider(
              initialRouteInformation: RouteInformation(
                uri: Uri.parse(
                  '/join/begonya-sitesi/units/d-14?token=SP-HANE-999&relationship=SPOUSE',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('public_registration_full_name_field')),
          'Zeynep Yılmaz',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_email_field')),
          'zeynep@example.com',
        );
        await tester.ensureVisible(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pumpAndSettle();

        expect(repo.unitCalls, 1);
        expect(repo.lastUnitRequest?.token, 'SP-HANE-999');
        expect(repo.lastUnitRequest?.relationship, 'SPOUSE');
        expect(
          find.byKey(const Key('public_registration_unit_success')),
          findsOneWidget,
        );
        expect(find.text('SP-TEMP-2026'), findsOneWidget);
        // The internal scope code never reaches the applicant.
        expect(find.textContaining('UNIT_ONLY'), findsNothing);
        expect(
          find.textContaining('Yetki: yalnızca A Blok D:1'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Bu şifre yalnızca şimdi gösterilir'),
          findsOneWidget,
        );
      },
    );

    // covers: SC-04-03-02
    testWidgets(
      'fresh signed-out web load at /join/{slug}?token=... resolves initial browser path from / and returns to login once done',
      (tester) async {
        final controller = DashboardController(
          startAuthenticated: false,
          isTestMode: true,
        );
        addTearDown(controller.dispose);
        final repo = _SpyPublicRegistrationRepository();

        await tester.pumpWidget(
          SitePulseApp(
            controller: controller,
            publicRegistrationRepository: repo,
            initialBrowserUriProvider: () => Uri.parse(
              'https://sitepulse.app/join/begonya-sitesi?token=SP-INV-WEB',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(PublicRegistrationScreen), findsOneWidget);
        // The link supplies the code, so the applicant is not shown it.
        expect(
          find.byKey(const Key('public_registration_submit_button')),
          findsOneWidget,
        );
        expect(find.text('SP-INV-WEB'), findsNothing);

        await tester.ensureVisible(
          find.byKey(const Key('public_registration_back_to_login')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('public_registration_back_to_login')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(PublicRegistrationScreen), findsNothing);
      },
    );

    // covers: SC-04-03-03
    testWidgets(
      'API-backed site invite rejects invalid or expired token and transitions to invalid-link state',
      (tester) async {
        final client = SitePulseApiClient(
          sessionStore: SessionStore(allowCookieRefresh: false),
          baseUrlOverride: 'https://api.example.test',
          transport: MockClient((request) async {
            if (request.url.path == '/api/v1/public/invitations/check') {
              return http.Response('{"site_name":"Begonya Sitesi"}', 200);
            }
            expect(
              request.url.path,
              '/api/v1/registration/submit/begonya-sitesi',
            );
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['token'], 'SP-INV-EXPIRED');
            return http.Response(
              jsonEncode({
                'error': {
                  'code': 'INVALID_INVITATION',
                  'message': 'Invitation token has expired.',
                },
              }),
              400,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );
        final repo = ApiPublicRegistrationRepository(client: client);

        await tester.pumpWidget(
          buildScreen(
            const PublicRegistrationRouteTarget(
              siteSlug: 'begonya-sitesi',
              token: 'SP-INV-EXPIRED',
            ),
            repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('public_registration_block_field')),
          'B Blok',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_unit_no_field')),
          '18',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_full_name_field')),
          'Kerem Yılmaz',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_email_field')),
          'kerem.yilmaz@gmail.com',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_phone_field')),
          '0532 123 45 67',
        );
        await tester.ensureVisible(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('public_registration_invalid_token')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'leaving route before delayed submission settles does not notify disposed view model',
      (tester) async {
        final completer = Completer<PendingSelfRegistrationResult>();
        final repo = _DelayedPublicRegistrationRepository(completer);

        await tester.pumpWidget(
          buildScreen(
            const PublicRegistrationRouteTarget(
              siteSlug: 'begonya-sitesi',
              token: 'SP-INV-SLOW',
            ),
            repo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('public_registration_block_field')),
          'B Blok',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_unit_no_field')),
          '18',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_full_name_field')),
          'Kerem Yılmaz',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_email_field')),
          'kerem.yilmaz@gmail.com',
        );
        await tester.enterText(
          find.byKey(const Key('public_registration_phone_field')),
          '0532 123 45 67',
        );
        await tester.ensureVisible(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('public_registration_submit_button')),
        );
        await tester.pump();

        // Navigate away while submission is still in flight.
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pump();

        completer.complete(
          PendingSelfRegistrationResult(
            requestId: 'req-late',
            siteId: '1',
            block: 'B Blok',
            unitNo: 18,
            floor: 0,
            fullName: 'Kerem Yılmaz',
            email: 'kerem.yilmaz@gmail.com',
            phone: '0532 123 45 67',
            isResident: false,
            status: 'PENDING',
            submittedAt: DateTime.utc(2026, 12, 19),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _DelayedPublicRegistrationRepository
    extends _SpyPublicRegistrationRepository {
  _DelayedPublicRegistrationRepository(this._completer);

  final Completer<PendingSelfRegistrationResult> _completer;

  @override
  Future<PendingSelfRegistrationResult> submitSiteRegistration(
    SiteSelfRegistrationRequest request,
  ) => _completer.future;
}
