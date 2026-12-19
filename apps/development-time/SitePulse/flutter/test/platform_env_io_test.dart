@Tags(['core'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/main.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/services/platform_env_io.dart';
import 'package:sitepulse_data/data/services/resident_dashboard_cache.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';

UserSession _residentSession(String email) => UserSession(
  id: email,
  fullName: 'Resident',
  email: email,
  phone: '',
  role: UserRole.homeOwner,
  siteName: 'Site A',
  unitName: 'A Blok 1',
  authProvider: AuthProvider.local,
  permissions: const [],
);

void main() {
  group('Non-web dart:io persistence and connectivity', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('sitepulse_env_test_');
      configurePlatformEnvForTest(preferencesDirectory: tempDir);
    });

    tearDown(() {
      resetPlatformEnvForTest();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('resolveDefaultDirectory uses durable app-private paths on mobile', () {
      final androidCache = Directory(
        '${tempDir.path}${Platform.pathSeparator}android_app${Platform.pathSeparator}cache',
      );
      final androidDir = IoPlatformPreferencesStore.resolveDefaultDirectory(
        isFlutterTestOverride: false,
        isWindowsOverride: false,
        isAndroidOverride: true,
        isIOSOverride: false,
        systemTempOverride: androidCache,
      );
      expect(androidDir.path, endsWith('files${Platform.pathSeparator}sitepulse'));
      expect(androidDir.path, isNot(contains('${Platform.pathSeparator}cache')));

      final store = IoPlatformPreferencesStore(directory: androidDir);
      store.write('probe_key', 'durable');
      expect(
        IoPlatformPreferencesStore(directory: androidDir).read('probe_key'),
        'durable',
      );

      final iosHome = Directory(
        '${tempDir.path}${Platform.pathSeparator}ios_sandbox',
      );
      final iosDir = IoPlatformPreferencesStore.resolveDefaultDirectory(
        isFlutterTestOverride: false,
        isWindowsOverride: false,
        isAndroidOverride: false,
        isIOSOverride: true,
        environmentOverride: {'HOME': iosHome.path},
        systemTempOverride: Directory('${tempDir.path}${Platform.pathSeparator}tmp'),
      );
      expect(
        iosDir.path,
        contains('Library${Platform.pathSeparator}Application Support${Platform.pathSeparator}sitepulse'),
      );
    });

    test('IoPlatformPreferencesStore persists and clears JSON on disk', () {
      final first = IoPlatformPreferencesStore(directory: tempDir);
      expect(first.read('theme_mode'), isNull);
      first.write('theme_mode', 'dark');
      expect(first.file.existsSync(), isTrue);

      final reopened = IoPlatformPreferencesStore(directory: tempDir);
      expect(reopened.read('theme_mode'), 'dark');

      reopened.write('theme_mode', null);
      expect(reopened.file.existsSync(), isFalse);
      final third = IoPlatformPreferencesStore(directory: tempDir);
      expect(third.read('theme_mode'), isNull);
    });

    // covers: SC-01-06-01, SC-01-06-03
    test('ResidentDashboardCache persists across simulated restart and clears', () {
      ResidentDashboardCache.save(
        email: 'resident@example.com',
        residentId: 'res-1',
        role: 'homeOwner',
        siteId: 'site-1',
        unitId: 'unit-1',
        data: {
          'site_title': 'Begonya Sitesi • A Blok D:1',
          'dues': [
            {
              'id': 'due-1',
              'period': '2026-12',
              'principal_amount': '1250.00',
              'delay_penalty': '0.00',
              'total_amount': '1250.00',
              'due_date': '2026-12-01',
              'days_overdue': 0,
              'status': 'PENDING',
            },
          ],
        },
      );

      resetPlatformPreferencesCacheForTest();

      final restored = ResidentDashboardCache.readSnapshot(
        _residentSession('resident@example.com').copyWith(id: 'res-1'),
        siteId: 'site-1',
        unitId: 'unit-1',
      );
      expect(restored, isNotNull);
      expect(restored!.dues.single.totalAmount.toString(), '1250');

      ResidentDashboardCache.clear();
      resetPlatformPreferencesCacheForTest();
      expect(
        ResidentDashboardCache.readSnapshot(
          _residentSession('resident@example.com').copyWith(id: 'res-1'),
          siteId: 'site-1',
          unitId: 'unit-1',
        ),
        isNull,
      );
    });

    test(
      'defaultOfflineProbe detects endpoint unreachability even with active network interface',
      () async {
        final realInterfaces = await NetworkInterface.list(
          includeLoopback: true,
          includeLinkLocal: true,
        );
        expect(realInterfaces, isNotEmpty);

        // Empty interfaces -> offline.
        expect(
          await IoPlatformConnectivityMonitor.defaultOfflineProbe(
            listInterfaces: () async => const [],
          ),
          isTrue,
        );

        // Active interface + reachable local health endpoint -> online.
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((req) {
          req.response
            ..statusCode = HttpStatus.ok
            ..write('ok')
            ..close();
        });
        final healthUri = Uri.parse(
          'http://127.0.0.1:${server.port}/api/v1/health',
        );

        final monitor = IoPlatformConnectivityMonitor(
          probe: () => IoPlatformConnectivityMonitor.defaultOfflineProbe(
            listInterfaces: () async => realInterfaces,
            reachabilityUri: healthUri,
          ),
          pollInterval: const Duration(milliseconds: 25),
          enableMonitoring: true,
        );
        addTearDown(monitor.dispose);

        final emissions = <bool>[];
        final sub = monitor.changes.listen(emissions.add);
        addTearDown(sub.cancel);

        expect(await monitor.refresh(), isFalse);
        expect(monitor.isOffline, isFalse);

        // Close server while network interface stays up -> monitor transitions offline.
        await server.close(force: true);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(monitor.isOffline, isTrue);
        expect(emissions, contains(true));
      },
    );

    test(
      'SitePulseApiClient transport failure signals offline immediately',
      () async {
        configurePlatformEnvForTest(
          preferencesDirectory: tempDir,
          offlineProbe: () async => false,
          enableConnectivityMonitoring: true,
        );
        final events = <bool>[];
        final sub = platformOfflineChanges().listen(events.add);
        addTearDown(sub.cancel);

        final store = SessionStore(allowCookieRefresh: false)
          ..setSession({'access_token': 'tok', 'refresh_token': 'ref'});
        var failNetwork = true;
        final client = SitePulseApiClient(
          sessionStore: store,
          baseUrlOverride: 'https://api.sitepulse.test',
          transport: MockClient((request) async {
            if (failNetwork) {
              throw http.ClientException('network down', request.url);
            }
            return http.Response('{"ok":true}', 200);
          }),
        );

        await expectLater(
          client.get(client.uri('/api/v1/residents/u1/dashboard')),
          throwsA(isA<http.ClientException>()),
        );
        await Future<void>.delayed(Duration.zero);
        expect(isPlatformOffline(), isTrue);
        expect(events, [true]);

        failNetwork = false;
        await client.get(client.uri('/api/v1/residents/u1/dashboard'));
        await Future<void>.delayed(Duration.zero);
        expect(isPlatformOffline(), isFalse);
        expect(events, [true, false]);
      },
    );

    // covers: SC-01-06-01
    testWidgets(
      'native cold start offline restores authorized resident dashboard and offline banner in SitePulseApp',
      (tester) async {
        final previousTransport = ApiClient.transport;
        ApiClient.transport = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return http.Response(
              jsonEncode({
                'access_token': 'access-1',
                'refresh_token': 'refresh-1',
                'user': {
                  'id': 'res-42',
                  'email': 'ayse@example.com',
                  'full_name': 'Ayşe Yılmaz',
                  'phone': '0532 000 00 00',
                  'role': 'HOME_OWNER',
                  'site_id': 'site-9',
                  'unit_id': 'unit-42',
                  'permissions': ['UNIT_READ'],
                  'must_change_password': false,
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/residents/unit-42/dashboard') {
            return http.Response(
              jsonEncode({
                'site_title': 'Begonya Sitesi • A Blok D:42',
                'virtual_iban': 'TR64 0020 5000 0986 3791 6000 42',
                'advance_payment': '0.00',
                'dues': [
                  {
                    'id': 'due-42',
                    'period': '2026-12',
                    'principal_amount': '1423.33',
                    'delay_penalty': '0.00',
                    'total_amount': '1423.33',
                    'due_date': '2026-12-01',
                    'days_overdue': 0,
                    'status': 'PENDING',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/saas/sites') {
            return http.Response('[]', 200);
          }
          return http.Response('{}', 200);
        });
        addTearDown(() {
          ApiClient.transport = previousTransport;
          ApiClient.clearSession();
        });

        // 1. Authorized resident logs in online and syncs dashboard.
        final onlineController = DashboardController(isTestMode: false);
        final loggedIn = await onlineController.loginWithPassword(
          'ayse@example.com',
          'Password123!',
        );
        expect(loggedIn, isTrue);
        expect(onlineController.primaryDues.totalAmount.toString(), '1423.33');
        onlineController.dispose();

        // 2. Cold restart offline: clear in-memory tokens and preference cache,
        //    and simulate an unreachable network transport.
        ApiClient.clearSession();
        ApiClient.transport = MockClient(
          (request) async =>
              throw http.ClientException('offline', request.url),
        );
        resetPlatformPreferencesCacheForTest();
        configurePlatformEnvForTest(
          preferencesDirectory: tempDir,
          offlineProbe: () async => true,
          enableConnectivityMonitoring: false,
        );

        final coldController = DashboardController(
          startAuthenticated: false,
          isTestMode: false,
        );
        addTearDown(coldController.dispose);

        await tester.pumpWidget(
          SitePulseApp(
            key: const ValueKey('offline_cold'),
            controller: coldController,
            restoreSessionOnStart: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(coldController.isAuthenticated, isTrue);
        expect(coldController.isOffline, isTrue);
        expect(find.textContaining('Çevrimdışısınız'), findsOneWidget);
        expect(find.text('₺1.423,33'), findsWidgets);

        // 3. When online on cold start without a token, login screen is shown.
        ApiClient.clearSession();
        resetPlatformPreferencesCacheForTest();
        configurePlatformEnvForTest(
          preferencesDirectory: tempDir,
          offlineProbe: () async => false,
          enableConnectivityMonitoring: false,
        );
        final onlineColdController = DashboardController(
          startAuthenticated: false,
          isTestMode: false,
        );
        addTearDown(onlineColdController.dispose);
        await tester.pumpWidget(
          SitePulseApp(
            key: const ValueKey('online_cold'),
            controller: onlineColdController,
            restoreSessionOnStart: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(onlineColdController.isAuthenticated, isFalse);

        // 4. Explicit logout removes cached offline session from disk.
        coldController.logout();
        resetPlatformPreferencesCacheForTest();
        configurePlatformEnvForTest(
          preferencesDirectory: tempDir,
          offlineProbe: () async => true,
          enableConnectivityMonitoring: false,
        );
        final loggedOutCold = DashboardController(
          startAuthenticated: false,
          isTestMode: false,
        );
        addTearDown(loggedOutCold.dispose);
        expect(
          await restoreNativeOfflineSessionIfPresent(
            loggedOutCold,
            isWebOverride: false,
          ),
          isFalse,
        );
        expect(loggedOutCold.isAuthenticated, isFalse);
      },
    );

    // covers: SC-01-06-01, SC-01-06-03
    test(
      'sessionExpired clears persisted offline dashboard and blocks next offline cold start',
      () async {
        final previousTransport = ApiClient.transport;
        ApiClient.transport = MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return http.Response(
              jsonEncode({
                'access_token': 'access-exp',
                'refresh_token': 'refresh-exp',
                'user': {
                  'id': 'res-99',
                  'email': 'mehmet@example.com',
                  'full_name': 'Mehmet Kaya',
                  'phone': '0532 000 00 99',
                  'role': 'HOME_OWNER',
                  'site_id': 'site-9',
                  'unit_id': 'unit-99',
                  'permissions': ['UNIT_READ'],
                  'must_change_password': false,
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/v1/residents/unit-99/dashboard') {
            return http.Response(
              jsonEncode({
                'site_title': 'Begonya Sitesi • B Blok D:99',
                'dues': [
                  {
                    'id': 'due-99',
                    'period': '2026-12',
                    'principal_amount': '900.00',
                    'delay_penalty': '0.00',
                    'total_amount': '900.00',
                    'due_date': '2026-12-01',
                    'days_overdue': 0,
                    'status': 'PENDING',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('[]', 200);
        });
        addTearDown(() {
          ApiClient.transport = previousTransport;
          ApiClient.clearSession();
        });

        final controller = DashboardController(isTestMode: false);
        addTearDown(controller.dispose);
        expect(
          await controller.loginWithPassword('mehmet@example.com', 'Secret123!'),
          isTrue,
        );
        expect(ResidentDashboardCache.readAuthorizedOfflineSession(), isNotNull);

        // Simulate online session rejection / expiration.
        final epoch = ApiClient.shared.sessionStore.sessionEpoch;
        ApiClient.shared.sessionStore.expireIfEpochUnchanged(epoch);
        expect(controller.isAuthenticated, isFalse);
        expect(ResidentDashboardCache.readAuthorizedOfflineSession(), isNull);

        // Next offline cold start must reject restoring the expired session.
        resetPlatformPreferencesCacheForTest();
        configurePlatformEnvForTest(
          preferencesDirectory: tempDir,
          offlineProbe: () async => true,
          enableConnectivityMonitoring: false,
        );
        final coldAfterExpiry = DashboardController(
          startAuthenticated: false,
          isTestMode: false,
        );
        addTearDown(coldAfterExpiry.dispose);
        expect(
          await restoreNativeOfflineSessionIfPresent(
            coldAfterExpiry,
            isWebOverride: false,
          ),
          isFalse,
        );
        expect(coldAfterExpiry.isAuthenticated, isFalse);
      },
    );
  });
}
