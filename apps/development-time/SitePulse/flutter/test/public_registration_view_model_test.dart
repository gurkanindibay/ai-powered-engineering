@Tags(['auth', 'residents', 'ui'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/ui/features/registration/view_models/public_registration_controller.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_public_registration_repository.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/public_registration_models.dart';
import 'package:sitepulse_domain/domain/repositories/public_registration_repository.dart';

class _FakePublicRegistrationRepository
    implements PublicRegistrationRepository {
  SiteSelfRegistrationRequest? lastSiteRequest;
  UnitResidentRegistrationRequest? lastUnitRequest;
  Object? siteError;
  Object? unitError;
  PendingSelfRegistrationResult siteResponse = PendingSelfRegistrationResult(
    requestId: '42',
    siteId: '1',
    block: 'B Blok',
    unitNo: 18,
    floor: 4,
    fullName: 'Kerem Yılmaz',
    email: 'kerem.yilmaz@gmail.com',
    phone: '05321234567',
    isResident: false,
    status: 'PENDING',
    submittedAt: DateTime.utc(2026, 12, 19),
  );
  UnitResidentRegistrationResult unitResponse = UnitResidentRegistrationResult(
    residentId: '99',
    fullName: 'Zeynep Yılmaz',
    email: 'zeynep@example.com',
    phone: '05321112233',
    unitId: 'd-14',
    role: 'HOME_RESIDENT',
    temporaryPassword: 'TempPass-2026!',
    permissionScope: 'UNIT_ONLY (d-14)',
    createdAt: DateTime.utc(2026, 12, 19),
  );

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
    lastSiteRequest = request;
    final err = siteError;
    if (err != null) throw err;
    return siteResponse;
  }

  @override
  Future<UnitResidentRegistrationResult> registerUnitResident(
    UnitResidentRegistrationRequest request,
  ) async {
    lastUnitRequest = request;
    final err = unitError;
    if (err != null) throw err;
    return unitResponse;
  }
}

void main() {
  group('PublicRegistrationRouteTarget.tryParse', () {
    test('parses site invite link /join/{slug}?token=...', () {
      final target = PublicRegistrationRouteTarget.tryParse(
        Uri.parse('https://sitepulse.app/join/begonya-sitesi?token=SP-INV-123'),
      );
      expect(target, isNotNull);
      expect(target!.siteSlug, 'begonya-sitesi');
      expect(target.token, 'SP-INV-123');
      expect(target.isUnitInvite, isFalse);
      expect(target.hasValidLinkStructure, isTrue);
    });

    test('parses unit invite link /join/{slug}/units/{unitId}?token=...', () {
      final target = PublicRegistrationRouteTarget.tryParse(
        Uri.parse(
          'https://sitepulse.app/join/begonya-sitesi/units/d-14?token=SP-HANE-456&relationship=SPOUSE',
        ),
      );
      expect(target, isNotNull);
      expect(target!.siteSlug, 'begonya-sitesi');
      expect(target.unitId, 'd-14');
      expect(target.token, 'SP-HANE-456');
      expect(target.relationship, 'SPOUSE');
      expect(target.isUnitInvite, isTrue);
      expect(target.hasValidLinkStructure, isTrue);
    });

    test('marks incomplete /join paths as invalid link structure', () {
      final bare = PublicRegistrationRouteTarget.tryParse(Uri.parse('/join'));
      expect(bare, isNotNull);
      expect(bare!.hasValidLinkStructure, isFalse);

      final missingUnit = PublicRegistrationRouteTarget.tryParse(
        Uri.parse('/join/begonya-sitesi/units'),
      );
      expect(missingUnit, isNotNull);
      expect(missingUnit!.hasValidLinkStructure, isFalse);
    });

    test('returns null for non-join routes', () {
      expect(
        PublicRegistrationRouteTarget.tryParse(Uri.parse('/login')),
        isNull,
      );
    });
  });

  group('ApiPublicRegistrationRepository', () {
    test('submits site self-registration payload to /api/v1/registration/submit/{slug}', () async {
      late http.Request captured;
      final client = SitePulseApiClient(
        sessionStore: SessionStore(allowCookieRefresh: false),
        baseUrlOverride: 'https://api.example.test',
        transport: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'request_id': '101',
              'site_id': '1',
              'block': 'B Blok',
              'unit_no': 18,
              'floor': 4,
              'full_name': 'Kerem Yılmaz',
              'email': 'kerem.yilmaz@gmail.com',
              'phone': '0532 123 45 67',
              'is_resident': false,
              'status': 'PENDING',
              'submitted_at': '2026-12-19T18:30:00Z',
            }),
            201,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final repo = ApiPublicRegistrationRepository(client: client);

      final result = await repo.submitSiteRegistration(
        const SiteSelfRegistrationRequest(
          siteSlug: 'begonya-sitesi',
          token: 'SP-INV-ABC',
          block: 'B Blok',
          unitNo: 18,
          floor: 4,
          fullName: 'Kerem Yılmaz',
          email: 'kerem.yilmaz@gmail.com',
          phone: '0532 123 45 67',
          isResident: false,
        ),
      );

      expect(captured.method, 'POST');
      expect(captured.url.path, '/api/v1/registration/submit/begonya-sitesi');
      expect(jsonDecode(captured.body), {
        'block': 'B Blok',
        'unit_no': 18,
        'floor': 4,
        'full_name': 'Kerem Yılmaz',
        'email': 'kerem.yilmaz@gmail.com',
        'phone': '0532 123 45 67',
        'is_resident': false,
        'token': 'SP-INV-ABC',
      });
      expect(result.requestId, '101');
      expect(result.status, 'PENDING');
    });

    test(
      'submits unit co-resident payload to /api/v1/home-residents/register',
      () async {
        late http.Request captured;
        final client = SitePulseApiClient(
          sessionStore: SessionStore(allowCookieRefresh: false),
          baseUrlOverride: 'https://api.example.test',
          transport: MockClient((request) async {
            captured = request;
            return http.Response(
              jsonEncode({
                'resident_id': '55',
                'full_name': 'Zeynep Yılmaz',
                'email': 'zeynep@example.com',
                'phone': '0532 111 22 33',
                'unit_id': 'd-14',
                'role': 'HOME_RESIDENT',
                'temporary_password': 'SP-PASS-99',
                'permission_scope': 'UNIT_ONLY (d-14)',
                'created_at': '2026-12-19T18:30:00Z',
              }),
              201,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );
        final repo = ApiPublicRegistrationRepository(client: client);

        final result = await repo.registerUnitResident(
          const UnitResidentRegistrationRequest(
            token: 'SP-HANE-XYZ',
            fullName: 'Zeynep Yılmaz',
            email: 'zeynep@example.com',
            phone: '0532 111 22 33',
            relationship: 'SPOUSE',
          ),
        );

        expect(captured.method, 'POST');
        expect(captured.url.path, '/api/v1/home-residents/register');
        expect(jsonDecode(captured.body), {
          'token': 'SP-HANE-XYZ',
          'full_name': 'Zeynep Yılmaz',
          'email': 'zeynep@example.com',
          'phone': '0532 111 22 33',
          'relationship': 'SPOUSE',
        });
        expect(result.unitId, 'd-14');
        expect(result.temporaryPassword, 'SP-PASS-99');
      },
    );
  });

  group('PublicRegistrationViewModel', () {
    test(
      'transitions to submittedPending on successful site submission',
      () async {
        final repo = _FakePublicRegistrationRepository();
        final vm = PublicRegistrationViewModel(
          target: const PublicRegistrationRouteTarget(
            siteSlug: 'begonya-sitesi',
            token: 'SP-INV-1',
          ),
          repository: repo,
        );
        addTearDown(vm.dispose);

        vm.setOccupancyRole(RegistrationOccupancyRole.resident);
        final ok = await vm.submitSiteRegistration(
          token: 'SP-INV-1',
          block: 'B Blok',
          unitNo: 18,
          floor: 2,
          fullName: 'Kerem Yılmaz',
          email: 'kerem@example.com',
          phone: '05321234567',
        );

        expect(ok, isTrue);
        expect(vm.stage, PublicRegistrationStage.submittedPending);
        expect(vm.pendingResult?.requestId, '42');
        expect(repo.lastSiteRequest?.isResident, isTrue);
      },
    );

    test(
      'transitions to invalidToken when backend rejects expired or used token',
      () async {
        final repo = _FakePublicRegistrationRepository()
          ..unitError = const ApiException(
            statusCode: 400,
            code: 'INVALID_INVITATION',
            message: 'Invitation token has expired.',
          );
        final vm = PublicRegistrationViewModel(
          target: const PublicRegistrationRouteTarget(
            siteSlug: 'begonya-sitesi',
            unitId: 'd-14',
            token: 'SP-HANE-OLD',
            isUnitPath: true,
          ),
          repository: repo,
        );
        addTearDown(vm.dispose);

        final ok = await vm.submitUnitRegistration(
          token: 'SP-HANE-OLD',
          fullName: 'Zeynep Yılmaz',
          email: 'zeynep@example.com',
        );

        expect(ok, isFalse);
        expect(vm.stage, PublicRegistrationStage.invalidToken);
        expect(vm.errorMessage, contains('süresi dolmuş'));
      },
    );

    test(
      'an unknown unit conflict does not claim the email has an account',
      () async {
        final repo = _FakePublicRegistrationRepository()
          ..unitError = const ApiException(
            statusCode: 409,
            code: 'CONFLICT',
            message: 'Duplicate email',
          );
        final vm = PublicRegistrationViewModel(
          target: const PublicRegistrationRouteTarget(
            siteSlug: 'site',
            unitId: 'unit',
            token: 'token',
            isUnitPath: true,
          ),
          repository: repo,
        );
        addTearDown(vm.dispose);
        expect(
          await vm.submitUnitRegistration(
            token: 'token',
            fullName: 'Name',
            email: 'a@example.com',
          ),
          isFalse,
        );
        expect(vm.stage, PublicRegistrationStage.form);
        expect(vm.errorMessage, isNot(contains('zaten kayıtlı')));
      },
    );

    test(
      'an empty household explains why the unit invite cannot be used',
      () async {
        final repo = _FakePublicRegistrationRepository()
          ..unitError = const ApiException(
            statusCode: 409,
            code: 'NO_ACTIVE_HOUSEHOLD',
            message: 'The unit has no active household',
          );
        final vm = PublicRegistrationViewModel(
          target: const PublicRegistrationRouteTarget(
            siteSlug: 'site',
            unitId: 'unit',
            token: 'token',
            isUnitPath: true,
          ),
          repository: repo,
        );
        addTearDown(vm.dispose);
        expect(
          await vm.submitUnitRegistration(
            token: 'token',
            fullName: 'Name',
            email: 'a@example.com',
          ),
          isFalse,
        );
        expect(vm.stage, PublicRegistrationStage.form);
        expect(vm.errorMessage, contains('Site yöneticinizle'));
        expect(vm.errorMessage, isNot(contains('zaten kayıtlı')));
      },
    );

    test('a coded account conflict still explains sign-in', () async {
      final repo = _FakePublicRegistrationRepository()
        ..unitError = const ApiException(
          statusCode: 409,
          code: 'ACCOUNT_EXISTS',
          message: 'Account exists',
        );
      final vm = PublicRegistrationViewModel(
        target: const PublicRegistrationRouteTarget(
          siteSlug: 'site',
          unitId: 'unit',
          token: 'token',
          isUnitPath: true,
        ),
        repository: repo,
      );
      addTearDown(vm.dispose);
      expect(
        await vm.submitUnitRegistration(
          token: 'token',
          fullName: 'Name',
          email: 'a@example.com',
        ),
        isFalse,
      );
      expect(vm.stage, PublicRegistrationStage.form);
      expect(vm.errorMessage, contains('zaten kayıtlı'));
    });

    // covers: SC-04-03-14
    test('reports an existing pending application without suggesting sign-in', () async {
      final repo = _FakePublicRegistrationRepository()
        ..siteError = const ApiException(
          statusCode: 409,
          code: 'REGISTRATION_PENDING',
          message:
              'A pending registration for this email and flat already exists.',
        );
      final vm = PublicRegistrationViewModel(
        target: const PublicRegistrationRouteTarget(
          siteSlug: 'begonya-sitesi',
          token: 'SP-INV-1',
        ),
        repository: repo,
      );
      addTearDown(vm.dispose);
      final ok = await vm.submitSiteRegistration(
        token: 'SP-INV-1',
        block: 'B Blok',
        unitNo: 18,
        floor: 2,
        fullName: 'Kerem Yılmaz',
        email: 'existing@example.com',
        phone: '05321234567',
      );
      expect(ok, isFalse);
      expect(vm.stage, PublicRegistrationStage.form);
      expect(vm.errorMessage, contains('onay bekliyor'));
    });

    test('keeps form stage and reports duplicate email conflict', () async {
      final repo = _FakePublicRegistrationRepository()
        ..siteError = const ApiException(
          statusCode: 409,
          code: 'ACCOUNT_EXISTS',
          message: 'An account with this email address already exists',
        );
      final vm = PublicRegistrationViewModel(
        target: const PublicRegistrationRouteTarget(
          siteSlug: 'begonya-sitesi',
          token: 'SP-INV-1',
        ),
        repository: repo,
      );
      addTearDown(vm.dispose);

      final ok = await vm.submitSiteRegistration(
        token: 'SP-INV-1',
        block: 'B Blok',
        unitNo: 18,
        floor: 2,
        fullName: 'Kerem Yılmaz',
        email: 'existing@example.com',
        phone: '05321234567',
      );

      expect(ok, isFalse);
      expect(vm.stage, PublicRegistrationStage.form);
      expect(vm.errorMessage, contains('zaten kayıtlı'));
    });
  });
}
