@Tags(['ui', 'ux'])
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse/ui/auth/force_password_change_screen.dart';
import 'package:sitepulse/ui/auth/login_screen.dart';
import 'package:sitepulse/ui/components/announcement_composer_page.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/components/dues_management_view.dart';
import 'package:sitepulse/ui/components/payment_checkout_dialog.dart';
import 'package:sitepulse/ui/components/profile_role_sheet.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/dashboard_screen.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_page_header.dart';
import 'package:sitepulse/ui/residents/owners_residents_module_page.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import 'support/fake_person_repository.dart';
import 'support/ux_audit_harness.dart';
import 'test_fixtures.dart';

const bool _dumpAuditJson =
    bool.fromEnvironment('UX_AUDIT_DUMP', defaultValue: false);

/// Ratcheted empirical baseline recorded on 2026-11-29 (see
/// `docs/ux/UX_USABILITY_ANALYSIS_2026-11-29.md`).
///
/// Counts may ONLY go down as UX issues are fixed; any PR that introduces a
/// new overflow, contrast violation or undersized touch target fails CI.
const Map<String, ({int overflows, int contrast, int touchTargets})>
    _kUxRatchetBaseline = {
  'LoginScreen': (overflows: 0, contrast: 0, touchTargets: 0),
  'ResidentHome(HomeOwner)': (overflows: 0, contrast: 0, touchTargets: 28),
  'ResidentMyUnit': (overflows: 0, contrast: 0, touchTargets: 24),
  'SiteManagerCockpit': (overflows: 0, contrast: 0, touchTargets: 2),
  'DuesManagementView': (overflows: 0, contrast: 0, touchTargets: 174),
  'OwnersResidentsModulePage': (overflows: 0, contrast: 0, touchTargets: 12),
  'SiteManagerZeroData': (overflows: 0, contrast: 0, touchTargets: 2),
  'AuditorFinanceDesk': (overflows: 0, contrast: 0, touchTargets: 0),
  'SaasAdminDashboard': (overflows: 0, contrast: 0, touchTargets: 42),
  'PaymentCheckoutDialog': (overflows: 0, contrast: 0, touchTargets: 18),
  'ProfileRoleSheet': (overflows: 0, contrast: 0, touchTargets: 0),
  'ForcePasswordChangeScreen': (overflows: 0, contrast: 0, touchTargets: 0),
  'AnnouncementComposerPage': (overflows: 0, contrast: 0, touchTargets: 0),
  'AppFullscreenPage.pushConfirmation': (
    overflows: 0,
    contrast: 0,
    touchTargets: 0,
  ),
};

DashboardController _populatedController({
  bool signedIn = true,
  UserRole role = UserRole.homeOwner,
}) {
  final c = DashboardController(startAuthenticated: false);
  c.loadTestFixtures();
  if (signedIn) {
    c.loginAs(role: role);
  }
  return c;
}

void _assertRatchet(UxScreenAuditResult result) {
  if (_dumpAuditJson) {
    debugPrint('UX_AUDIT_JSON:${jsonEncode(result.toJson())}');
  }
  final cap = _kUxRatchetBaseline[result.screen]!;
  expect(result.cellsEvaluated, 12);
  expect(result.exceptionCount, 0, reason: result.toPrettyJson());
  expect(result.fontFloorViolationCount, 0, reason: result.toPrettyJson());
  expect(result.unlabeledTapTargetCount, 0, reason: result.toPrettyJson());
  expect(result.nonTabularMoneyCount, 0, reason: result.toPrettyJson());
  expect(result.formUsabilityViolationCount, 0, reason: result.toPrettyJson());
  expect(
    result.overflowCount,
    lessThanOrEqualTo(cap.overflows),
    reason: 'New layout overflow introduced in ${result.screen}:\n'
        '${result.toPrettyJson()}',
  );
  expect(
    result.contrastFailureCount,
    lessThanOrEqualTo(cap.contrast),
    reason: 'New WCAG AA contrast regression in ${result.screen}:\n'
        '${result.toPrettyJson()}',
  );
  expect(
    result.touchTargetViolationCount,
    lessThanOrEqualTo(cap.touchTargets),
    reason: 'New <48dp touch-target regression in ${result.screen}:\n'
        '${result.toPrettyJson()}',
  );
}

void main() {
  group('UxAuditRunner harness self-verification', () {
    testWidgets('detects horizontal RenderFlex overflow cleanly',
        (tester) async {
      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'synthetic-overflow',
        config: UxMatrixConfig.singleCell(viewport: UxViewport.smallPhone320),
        buildScreen: () => const Scaffold(
          body: Row(
            children: [
              SizedBox(width: 240, height: 48),
              SizedBox(width: 240, height: 48),
            ],
          ),
        ),
      );
      expect(result.overflowCount, greaterThanOrEqualTo(1));
      expect(result.byRule('UX-03-OVERFLOW').first.severity, 'high');
    });

    testWidgets('detects undersized touch target below 48 dp', (tester) async {
      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'synthetic-small-target',
        config: UxMatrixConfig.singleCell(viewport: UxViewport.mobile390),
        buildScreen: () => Scaffold(
          body: Center(
            child: InkWell(
              onTap: () {},
              child: const SizedBox(
                width: 28,
                height: 28,
                child: Icon(Icons.close, size: 16),
              ),
            ),
          ),
        ),
      );
      expect(result.touchTargetViolationCount, 1);
      expect(result.byRule('UX-02-TOUCH-TARGET').first.severity, 'high');
    });

    testWidgets('detects missing IconButton tooltip and hint-only TextField',
        (tester) async {
      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'synthetic-form-a11y',
        config: UxMatrixConfig.singleCell(viewport: UxViewport.mobile390),
        buildScreen: () => Scaffold(
          body: Column(
            children: [
              IconButton(onPressed: () {}, icon: const Icon(Icons.edit)),
              const TextField(
                decoration: InputDecoration(hintText: 'E-posta giriniz'),
              ),
            ],
          ),
        ),
      );
      expect(result.byRule('UX-01-ICON-TOOLTIP').length, 1);
      expect(result.byRule('UX-05-HINT-ONLY').length, 1);
      expect(result.byRule('UX-05-BARE-TEXTFIELD').length, 1);
      expect(result.byRule('UX-05-MISSING-INPUT-ACTION').length, 1);
    });

    testWidgets('detects sub-12dp font and non-tabular currency text',
        (tester) async {
      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'synthetic-typography',
        config: UxMatrixConfig.singleCell(viewport: UxViewport.mobile390),
        buildScreen: () => const Scaffold(
          body: Column(
            children: [
              Text('Tiny caption', style: TextStyle(fontSize: 10)),
              // The theme enables tabular figures, so a violation has to drop them.
              Text('₺1.423,33', style: TextStyle(fontSize: 16, fontFeatures: [])),
            ],
          ),
        ),
      );
      expect(result.fontFloorViolationCount, 1);
      expect(result.nonTabularMoneyCount, 1);
    });

    testWidgets('passes a clean standards-compliant screen with zero findings',
        (tester) async {
      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'synthetic-compliant',
        config: UxMatrixConfig.standard(),
        buildScreen: () => Scaffold(
          appBar: AppBar(
            title: const Text('Örnek Ekran'),
            actions: [
              IconButton(
                tooltip: 'Yenile',
                onPressed: () {},
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Form(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '₺1.423,33',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  TextFormField(
                    decoration: const InputDecoration(
                      labelText: 'Tutar',
                      hintText: '0,00',
                    ),
                    textInputAction: TextInputAction.done,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      onPressed: () {},
                      child: const Text('Kaydet'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(result.findings.length, 0, reason: result.toPrettyJson());
      expect(result.cellsEvaluated, 12);
    });
  });

  group('SitePulse multi-role UX & usability audit suite', () {
    // covers: SC-06-05-05
    testWidgets('Live profile hides role simulation controls even in debug mode',
        (tester) async {
      final controller = _populatedController();
      controller.isTestMode = false;
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ProfileRoleSheet(
            controller: controller,
          ),
        ),
      );

      expect(find.text('Rol Önizleme (Hızlı Değiştir)'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
    });

    // covers: SC-06-05-10
    testWidgets('Test profile previews accountant and auditor roles',
        (tester) async {
      final controller = DashboardController(startAuthenticated: true);
      controller.isTestMode = true;
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () {
                  AppFullscreenPage.push<void>(
                    context: context,
                    builder: (_) => ProfileRoleSheet(
                      controller: controller,
                    ),
                  );
                },
                child: const Text('Open profile'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Muhasebeci'));
      await tester.pumpAndSettle();
      expect(controller.userRole, UserRole.accountant);
      expect(controller.userSession.hasPermission('PERIOD_CLOSE'), isTrue);

      await tester.tap(find.text('Open profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Denetçi'));
      await tester.pumpAndSettle();
      expect(controller.userRole, UserRole.auditor);
      expect(controller.userSession.hasPermission('AUDIT_LOG_READ'), isTrue);
    });

    // covers: SC-06-05-06
    testWidgets('sign-in form is empty and call-free outside test mode',
        (tester) async {
      final controller = DashboardController(startAuthenticated: false);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: LoginScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      final fields = tester.widgetList<TextField>(find.byType(TextField));
      expect(fields, hasLength(2));
      for (final field in fields) {
        expect(field.controller?.text, isEmpty);
      }
    });

    testWidgets('LoginScreen holds UX ratchet across 12 matrix cells',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'LoginScreen',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(signedIn: false);
          controllers.add(c);
          return LoginScreen(controller: c);
        },
      );
      _assertRatchet(result);
    });

    // covers: SC-06-05-07
    testWidgets('LoginScreen demo shortcuts have no overflow when toggled',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'LoginScreen',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(signedIn: false);
          controllers.add(c);
          return LoginScreen(controller: c);
        },
        afterPump: (tester) async {
          // Collapse and reopen so both states are laid out.
          final toggle = find.byKey(const Key('btn_toggle_dev_quick_login'));
          for (var i = 0; i < 2; i++) {
            await tester.ensureVisible(toggle);
            await tester.tap(toggle);
            await tester.pumpAndSettle();
          }
        },
      );

      expect(result.cellsEvaluated, 12);
      expect(result.overflowCount, 0, reason: result.toPrettyJson());
      expect(result.exceptionCount, 0, reason: result.toPrettyJson());
    });

    // covers: SC-06-05-07
    testWidgets('LoginScreen newly provisioned cards have no overflow',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'LoginScreen',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(signedIn: false);
          controllers.add(c);
          c.registerNewSite(
            name: 'Nilüfer Vadisi Konutları Toplu Yaşam Sitesi',
            city: 'Bursa',
            address: 'Nilüfer, Çamlık Cad. No:12',
            adminName: 'Serdar Akın',
            adminEmail: 'serdar@nilufervadisi.com',
            adminPhone: '0532 999 88 77',
            planType: 'PREMIUM',
          );
          c.registerHomeOwner(
            block: 'Kuzey Manzara Rezidans Blok',
            unitNo: 12,
            ownerName: 'Caner Yurt',
            email: 'caner@example.com',
            phone: '0543 222 33 44',
            duesAmount: Decimal.parse('1400.00'),
            isResident: true,
          );
          expect(c.provisionedCredentials, isNotNull);
          expect(c.provisionedHomeOwner, isNotNull);
          return LoginScreen(controller: c);
        },
      );

      expect(result.cellsEvaluated, 12);
      expect(result.overflowCount, 0, reason: result.toPrettyJson());
      expect(result.exceptionCount, 0, reason: result.toPrettyJson());
    });

    testWidgets('HomeOwner dashboard holds UX ratchet across 12 matrix cells',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'ResidentHome(HomeOwner)',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(role: UserRole.homeOwner);
          controllers.add(c);
          return DashboardScreen(controller: c);
        },
        afterPump: (t) async {
          await t.pump(const Duration(seconds: 5));
        },
      );
      _assertRatchet(result);
      expect(result.interactiveControlCount, greaterThanOrEqualTo(4));
    });

    testWidgets('HomeOwner My Unit tab holds UX ratchet across 12 matrix cells',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'ResidentMyUnit',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(role: UserRole.homeOwner);
          controllers.add(c);
          return DashboardScreen(controller: c, selectedTab: 1);
        },
        afterPump: (t) async {
          await t.pump(const Duration(seconds: 5));
        },
      );
      _assertRatchet(result);
    });

    testWidgets('SiteManager cockpit holds UX ratchet across 12 matrix cells',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'SiteManagerCockpit',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(role: UserRole.siteManager);
          controllers.add(c);
          return DashboardScreen(controller: c, selectedTab: 0);
        },
        afterPump: (t) async {
          await t.pump(const Duration(seconds: 5));
        },
      );
      _assertRatchet(result);
    });

    testWidgets('DuesManagementView holds UX ratchet across 12 matrix cells',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'DuesManagementView',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(role: UserRole.siteManager);
          controllers.add(c);
          return Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: DuesManagementView(controller: c),
            ),
          );
        },
      );
      _assertRatchet(result);
    });

    testWidgets(
        'OwnersResidentsModulePage holds UX ratchet across 12 matrix cells',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'OwnersResidentsModulePage',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(role: UserRole.siteManager);
          controllers.add(c);
          return Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: OwnersResidentsModulePage(
                  controller: c,
                  personRepository: FakePersonRepository(const {
                    1: 'Ahmet Yılmaz',
                    2: 'Zeynep Kaya',
                  }),
                ),
              ),
            ),
          );
        },
      );
      _assertRatchet(result);
    });

    testWidgets(
        'SiteManager zero-data guidance holds UX ratchet across 12 matrix cells',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'SiteManagerZeroData',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = DashboardController(startAuthenticated: false);
          c.loadZeroDataFixtures(role: UserRole.siteManager);
          controllers.add(c);
          return DashboardScreen(controller: c);
        },
      );
      _assertRatchet(result);
    });

    testWidgets('AuditorFinanceDesk holds UX ratchet across 12 matrix cells',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'AuditorFinanceDesk',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(role: UserRole.auditor);
          controllers.add(c);
          return DashboardScreen(controller: c);
        },
        afterPump: (t) async {
          await t.pump(const Duration(seconds: 5));
        },
      );
      _assertRatchet(result);
    });

    testWidgets('SaasAdminDashboard holds UX ratchet across 12 matrix cells',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'SaasAdminDashboard',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(role: UserRole.saasAdmin);
          controllers.add(c);
          return DashboardScreen(controller: c, selectedTab: 1);
        },
        afterPump: (t) async {
          await t.pump(const Duration(seconds: 5));
        },
      );
      _assertRatchet(result);
    });

    testWidgets('PaymentCheckoutDialog holds UX ratchet across 12 matrix cells',
        (tester) async {
      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'PaymentCheckoutDialog',
        config: UxMatrixConfig.standard(),
        buildScreen: () => PaymentCheckoutDialog(
          dues: TestFixtures.duesList.first,
          siteName: 'Begonya Sitesi',
          unitDesc: 'A Blok Daire 14',
          virtualIban: TestFixtures.defaultResidentUnit.virtualIban ?? '',
          isTest: true,
          unitId: TestFixtures.defaultResidentUnit.id,
        ),
      );
      _assertRatchet(result);
    });

    testWidgets('ProfileRoleSheet holds UX ratchet across 12 matrix cells',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'ProfileRoleSheet',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(role: UserRole.homeOwner);
          controllers.add(c);
          return ProfileRoleSheet(controller: c);
        },
      );
      _assertRatchet(result);
    });

    testWidgets(
        'audit entry button is shown only to roles with AUDIT_LOG_READ (R-10)',
        (tester) async {
      tester.view.physicalSize = UxViewport.mobile390.size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final resident = _populatedController(role: UserRole.homeResident);
      addTearDown(resident.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: ProfileRoleSheet(controller: resident)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('btn_security_center')), findsNothing);
      expect(find.text('Denetim kayıtları'), findsNothing);

      final manager = _populatedController(role: UserRole.siteManager);
      addTearDown(manager.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: ProfileRoleSheet(controller: manager)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('btn_security_center')), findsOneWidget);
      expect(find.text('Denetim kayıtları'), findsOneWidget);
    });

    testWidgets(
        'ForcePasswordChangeScreen and AnnouncementComposerPage hold clean UX ratchet',
        (tester) async {
      final controllers = <DashboardController>[];
      addTearDown(() {
        for (final c in controllers) {
          c.dispose();
        }
      });

      final pwResult = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'ForcePasswordChangeScreen',
        config: UxMatrixConfig.standard(),
        buildScreen: () {
          final c = _populatedController(role: UserRole.homeOwner);
          controllers.add(c);
          return ForcePasswordChangeScreen(controller: c);
        },
      );
      _assertRatchet(pwResult);

      final annResult = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'AnnouncementComposerPage',
        config: UxMatrixConfig.standard(),
        buildScreen: () => AnnouncementComposerPage(
          onSubmit: (_, __) async => true,
        ),
      );
      _assertRatchet(annResult);
    });

    testWidgets(
        'AppFullscreenPage.pushConfirmation holds UX ratchet across 12 matrix cells',
        (tester) async {
      final result = await UxAuditRunner.auditScreen(
        tester,
        screenName: 'AppFullscreenPage.pushConfirmation',
        config: UxMatrixConfig.standard(),
        buildScreen: () => Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                key: const Key('open_confirm_probe'),
                onPressed: () {
                  AppFullscreenPage.pushConfirmation(
                    context: context,
                    title: 'Kaydı Sil',
                    message:
                        'Bu işlem geri alınamaz. Devam etmek istiyor musunuz?',
                    confirmLabel: 'Sil',
                  );
                },
                child: const Text('Onay Aç'),
              ),
            ),
          ),
        ),
        afterPump: (t) async {
          await t.tap(find.byKey(const Key('open_confirm_probe')));
        },
      );
      _assertRatchet(result);
    });
  });

  group('Task usability & click-budget checks (UX-06, UX-07)', () {
    testWidgets(
        'resident sees debt amount immediately and reaches payment checkout in 1 tap',
        (tester) async {
      tester.view.physicalSize = UxViewport.mobile390.size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = _populatedController(role: UserRole.homeOwner);
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: DashboardScreen(controller: c)),
      );
      await tester.pumpAndSettle();

      // Primary job: balance visible above fold without navigation (0 taps).
      expect(find.byType(SpPageHeader), findsOneWidget);
      expect(find.text('₺1.423,33'), findsWidgets);

      // Click budget: reaching payment checkout takes 1 tap.
      final payButton = find.bySemanticsLabel(RegExp('Hemen Öde'));
      expect(payButton, findsOneWidget);
      await tester.ensureVisible(payButton);
      await tester.tap(payButton);
      await tester.pumpAndSettle();

      expect(find.byType(PaymentCheckoutDialog), findsOneWidget);
      expect(find.text('Aidat Ödeme Adımı'), findsOneWidget);
    });

    testWidgets(
        'manager reaches Dues, Residents and Own Flat within 1 tap with consistent header',
        (tester) async {
      tester.view.physicalSize = UxViewport.desktop1440.size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = _populatedController(role: UserRole.siteManager);
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: DashboardScreen(controller: c)),
      );
      await tester.pumpAndSettle();

      // Desktop uses NavigationRail instead of BottomNavigationBar.
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(BottomNavigationBar), findsNothing);
      expect(find.byType(SpPageHeader), findsOneWidget);

      await tester.tap(find.text('Aidat Yönetimi'));
      await tester.pumpAndSettle();
      expect(find.text('Aidat ve Tahsilat Yönetimi'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Sakinler & Malikler'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SpPageHeader), findsOneWidget);

      await tester.tap(find.text('Kendi Dairem'));
      await tester.pumpAndSettle();
      expect(c.siteAdminPath, SiteAdminActivePath.myFlatOwner);
      expect(find.byType(SpPageHeader), findsOneWidget);
    });
  });
}
