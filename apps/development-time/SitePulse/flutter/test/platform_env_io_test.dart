@Tags(['core'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_data/data/services/platform_env_io.dart';
import 'package:sitepulse_data/data/services/resident_dashboard_cache.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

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

      // Simulate cold restart by discarding the in-memory map while keeping disk file.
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

    test('defaultOfflineProbe detects empty interfaces and lookup failures', () async {
      expect(
        await IoPlatformConnectivityMonitor.defaultOfflineProbe(
          listInterfaces: () async => const [],
        ),
        isTrue,
      );

      final realInterfaces = await NetworkInterface.list(
        includeLoopback: true,
        includeLinkLocal: true,
      );
      expect(
        await IoPlatformConnectivityMonitor.defaultOfflineProbe(
          listInterfaces: () async => realInterfaces,
        ),
        isFalse,
      );

      expect(
        await IoPlatformConnectivityMonitor.defaultOfflineProbe(
          listInterfaces: () async => realInterfaces,
          reachabilityHost: 'offline.invalid',
          lookupHost: (_) async => throw const SocketException('unreachable'),
        ),
        isTrue,
      );

      expect(
        await IoPlatformConnectivityMonitor.defaultOfflineProbe(
          listInterfaces: () async => realInterfaces,
          reachabilityHost: 'api.sitepulse.test',
          lookupHost: (_) async => [InternetAddress.loopbackIPv4],
        ),
        isFalse,
      );
    });

    // covers: SC-01-06-01
    test(
      'DashboardController tracks connectivity changes and restores disk cache offline',
      () async {
        var simulatedOffline = true;
        configurePlatformEnvForTest(
          preferencesDirectory: tempDir,
          offlineProbe: () async => simulatedOffline,
          pollInterval: const Duration(milliseconds: 20),
          enableConnectivityMonitoring: true,
        );

        ResidentDashboardCache.save(
          email: 'resident@example.com',
          residentId: 'resident@example.com',
          role: 'homeOwner',
          siteId: 'site-a',
          unitId: 'unit-a',
          data: {
            'dues': [
              {
                'id': 'due-disk',
                'period': '2026-12',
                'principal_amount': '1550.50',
                'delay_penalty': '0.00',
                'total_amount': '1550.50',
                'due_date': '2026-12-01',
                'days_overdue': 0,
                'status': 'PENDING',
              },
            ],
          },
        );
        resetPlatformPreferencesCacheForTest();

        final previousTransport = ApiClient.transport;
        ApiClient.transport = MockClient(
          (request) async =>
              throw http.ClientException('offline', request.url),
        );
        addTearDown(() => ApiClient.transport = previousTransport);

        const unit = ApartmentUnit(
          id: 'unit-a',
          siteId: 'site-a',
          siteName: 'Site A',
          block: 'A',
          unitNo: 1,
          floor: 1,
          landShare: 1,
          ownerName: 'Resident',
          tenantName: '',
        );

        final controller = DashboardController(isTestMode: true)
          ..setActiveUnitForTesting(unit);
        controller.authSessionStore.userSession = _residentSession(
          'resident@example.com',
        );
        addTearDown(controller.dispose);

        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(controller.isOffline, isTrue);
        expect(isPlatformOffline(), isTrue);

        await controller.fetchResidentDashboard('unit-a');
        expect(controller.primaryDues.totalAmount.toString(), '1550.5');

        simulatedOffline = false;
        await Future<void>.delayed(const Duration(milliseconds: 45));
        expect(controller.isOffline, isFalse);
        expect(isPlatformOffline(), isFalse);
      },
    );
  });
}
