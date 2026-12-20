@Tags(['residents'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/residents/owners_residents_module_page.dart';
import 'package:sitepulse/ui/residents/person_profile_page.dart';
import 'package:sitepulse_data/data/datasources/person_directory_remote_datasource.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/services/person_directory_api.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/person_ref.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';

class _LoginRemovalApi extends PersonDirectoryApi {
  PersonLogin login;
  String role;
  List<String> allowedActions;
  bool requireStepUp;
  bool useLegacyForbiddenStepUpMessage;
  bool denyRbac;
  final List<int> removedPersonIds = [];
  int profileLoads = 0;

  _LoginRemovalApi({
    this.login = PersonLogin.active,
    this.role = 'HOME_OWNER',
    this.allowedActions = const [],
    this.requireStepUp = true,
    this.useLegacyForbiddenStepUpMessage = true,
    this.denyRbac = false,
  });

  @override
  Future<DirectoryPage> directory({
    String query = '',
    String? role,
    String? login,
    int page = 1,
    int pageSize = 25,
  }) async => DirectoryPage(
    items: [
      PersonSummary(
        personId: 42,
        fullName: 'Can Öztürk',
        email: 'can@example.com',
        phone: '0532 777 00 03',
        role: this.role,
        ownedUnits: 1,
        occupiedUnits: 1,
        login: this.login,
        version: 1,
        allowedActions: allowedActions,
      ),
    ],
    total: 1,
    page: page,
    pageSize: pageSize,
  );

  @override
  Future<PersonProfile> profile(int personId) async {
    profileLoads++;
    return PersonProfile(
      person: PersonSummary(
        personId: personId,
        fullName: 'Can Öztürk',
        email: 'can@example.com',
        phone: '0532 777 00 03',
        role: role,
        ownedUnits: 1,
        occupiedUnits: 1,
        login: login,
        version: 1,
        allowedActions: allowedActions,
      ),
      units: const [
        PersonUnit(
          unitId: 'u-1',
          block: 'B Blok',
          unitNo: 4,
          relation: 'OWNER',
          active: true,
        ),
      ],
    );
  }

  @override
  Future<void> removeLogin(int personId) async {
    if (denyRbac) {
      throw const ApiException(
        message: 'Permission denied',
        statusCode: 403,
        code: 'PERMISSION_DENIED',
      );
    }
    if (requireStepUp) {
      if (useLegacyForbiddenStepUpMessage) {
        throw const ApiException(
          message: 'Step-up authentication is required.',
          statusCode: 403,
          code: 'PERMISSION_DENIED',
        );
      }
      throw const ApiException(
        message: 'Step up',
        statusCode: 403,
        code: 'STEP_UP_REQUIRED',
      );
    }
    removedPersonIds.add(personId);
    login = PersonLogin.none;
  }
}

class _StubPersonRepository implements PersonRepository {
  @override
  Future<PersonSummary> create({
    required String fullName,
    String? phone,
    String? email,
    bool confirmDistinct = false,
  }) => throw UnimplementedError();

  @override
  Future<List<DuplicateCandidate>> findDuplicates({
    required String fullName,
    String? email,
    String? phone,
    int? excludePersonId,
  }) async => const [];

  @override
  Future<PersonSummary?> getById(int personId) async => null;

  @override
  PersonRef referenceFor(PersonSearchResult result) =>
      PersonRef.existing(result.person.personId);

  @override
  Future<PersonSearchPage> search({
    String query = '',
    String? context,
    String? unitId,
    int page = 1,
    int pageSize = 50,
  }) async =>
      const PersonSearchPage(items: [], total: 0, page: 1, pageSize: 50);

  @override
  Future<PersonSummary> update(
    int personId, {
    required int version,
    required String fullName,
    String? phone,
    String? email,
  }) => throw UnimplementedError();
}

Widget _host(Widget child) => MaterialApp(theme: AppTheme.light(), home: child);

void main() {
  late http.Client previousTransport;

  setUp(() {
    previousTransport = ApiClient.transport;
    ApiClient.transport = MockClient((request) async {
      if (request.url.path.endsWith('/auth/step-up')) {
        return http.Response(
          '{}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        '{}',
        200,
        headers: {'content-type': 'application/json'},
      );
    });
  });

  tearDown(() => ApiClient.transport = previousTransport);

  // covers: SC-12-07-04, SC-12-10-03
  testWidgets(
    'confirmed login removal verifies step-up, deletes login, and reloads card',
    (tester) async {
      final api = _LoginRemovalApi(
        login: PersonLogin.active,
        requireStepUp: true,
        useLegacyForbiddenStepUpMessage: true,
      );
      final changed = <PersonSummary>[];

      await tester.pumpWidget(
        _host(
          PersonProfilePage(
            personId: 42,
            api: api,
            repository: _StubPersonRepository(),
            onChanged: (p) async => changed.add(p),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('person_remove_login_btn')));
      await tester.tap(find.byKey(const Key('person_remove_login_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Giriş hesabını kaldır'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_confirm_cancel')));
      await tester.pumpAndSettle();
      expect(api.removedPersonIds, isEmpty);

      await tester.tap(find.byKey(const Key('person_remove_login_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('person_remove_login_confirm_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Şifrenizi doğrulayın'), findsOneWidget);
      api.requireStepUp = false;
      await tester.enterText(
        find.byKey(const Key('step_up_password')),
        'secret-pass',
      );
      await tester.tap(find.byKey(const Key('btn_step_up_verify')));
      await tester.pumpAndSettle();

      expect(api.removedPersonIds, [42]);
      expect(find.text('Giriş hesabı kaldırıldı.'), findsOneWidget);
      expect(find.byKey(const Key('person_open_login_btn')), findsOneWidget);
      expect(find.byKey(const Key('person_remove_login_btn')), findsNothing);
      expect(changed.single.login, PersonLogin.none);
    },
  );

  testWidgets('pending login shows both resend and remove login actions', (
    tester,
  ) async {
    final api = _LoginRemovalApi(
      login: PersonLogin.pending,
      requireStepUp: false,
    );
    await tester.pumpWidget(
      _host(
        PersonProfilePage(
          personId: 11,
          api: api,
          repository: _StubPersonRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('person_resend_activation_btn')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('person_remove_login_btn')), findsOneWidget);
  });

  // covers: SC-12-07-05
  testWidgets('RBAC hides remove button when canManageLogin is false', (
    tester,
  ) async {
    final api = _LoginRemovalApi(login: PersonLogin.active);
    await tester.pumpWidget(
      _host(
        PersonProfilePage(
          personId: 12,
          api: api,
          repository: _StubPersonRepository(),
          canManageLogin: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('person_remove_login_btn')), findsNothing);
  });

  testWidgets('RBAC 403 permission error is shown without prompting step-up', (
    tester,
  ) async {
    final api = _LoginRemovalApi(login: PersonLogin.active, denyRbac: true);
    await tester.pumpWidget(
      _host(
        PersonProfilePage(
          personId: 13,
          api: api,
          repository: _StubPersonRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('person_remove_login_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('person_remove_login_confirm_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Şifrenizi doğrulayın'), findsNothing);
    expect(find.text('Bu işlem için yetkiniz bulunmuyor.'), findsOneWidget);
  });

  // covers: SC-12-07-05
  testWidgets(
    'manager safeguard hides remove login action for SITE_MANAGER accounts',
    (tester) async {
      final api = _LoginRemovalApi(
        login: PersonLogin.active,
        role: 'SITE_MANAGER',
      );
      await tester.pumpWidget(
        _host(
          PersonProfilePage(
            personId: 14,
            api: api,
            repository: _StubPersonRepository(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('person_remove_login_btn')), findsNothing);
      expect(
        find.textContaining('Yönetici veya denetim rolündeki giriş hesapları'),
        findsOneWidget,
      );
    },
  );

  testWidgets('allowedActions without REMOVE_LOGIN hides remove login button', (
    tester,
  ) async {
    final api = _LoginRemovalApi(
      login: PersonLogin.active,
      allowedActions: const ['EDIT'],
    );
    await tester.pumpWidget(
      _host(
        PersonProfilePage(
          personId: 15,
          api: api,
          repository: _StubPersonRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('person_remove_login_btn')), findsNothing);
  });

  // covers: SC-12-07-05
  testWidgets(
    'OwnersResidentsModulePage wires PERSON_MANAGE permission into PersonProfilePage',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final api = _LoginRemovalApi(login: PersonLogin.active);
      final readOnlyController = DashboardController(isTestMode: true)
        ..loginAs(role: UserRole.accountant);
      addTearDown(readOnlyController.dispose);

      await tester.pumpWidget(
        _host(
          Scaffold(
            body: OwnersResidentsModulePage(
              controller: readOnlyController,
              initialSubTab: 1,
              personDirectoryGateway: api,
              personRepository: _StubPersonRepository(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Can Öztürk'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('person_remove_login_btn')), findsNothing);

      final managerController = DashboardController(isTestMode: true)
        ..loginAs(role: UserRole.siteManager);
      addTearDown(managerController.dispose);

      await tester.pumpWidget(
        _host(
          Scaffold(
            body: OwnersResidentsModulePage(
              controller: managerController,
              initialSubTab: 1,
              personDirectoryGateway: api,
              personRepository: _StubPersonRepository(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Can Öztürk'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('person_remove_login_btn')), findsOneWidget);
    },
  );

  test('remote datasource sends DELETE /api/v1/site-admin/persons/{id}/login', () async {
    late http.Request sent;
    final store = SessionStore(allowCookieRefresh: false)
      ..setSession({'access_token': 'manager', 'refresh_token': 'refresh'});
    final client = SitePulseApiClient(
      sessionStore: store,
      baseUrlOverride: 'https://api.sitepulse.test',
      transport: MockClient((request) async {
        sent = request;
        return http.Response('', 204);
      }),
    );
    final ds = PersonDirectoryRemoteDatasource(client: client);
    await ds.removeLogin(77);
    expect(sent.method, 'DELETE');
    expect(sent.url.path, '/api/v1/site-admin/persons/77/login');
  });
}
