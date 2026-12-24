import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/permissions/permission_catalog.dart';
import 'package:sitepulse/ui/components/permissions/permissions_page.dart';
import 'package:sitepulse/ui/components/profile_role_sheet.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/dashboard/role_permission_scopes.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';

UserSession _session(UserRole role, {List<PermissionScope>? permissions}) =>
    UserSession(
      id: 'u1',
      fullName: 'Ayşe Yılmaz',
      email: 'ayse@example.com',
      phone: '',
      role: role,
      siteName: 'Begonya Sitesi',
      unitName: 'A Blok D:1',
      authProvider: AuthProvider.local,
      permissions: permissions ?? permissionScopesFor(role),
    );

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  double textScale = 1,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child ?? const SizedBox.shrink(),
      ),
      home: home,
    ),
  );
  await tester.pumpAndSettle();
}

/// `UnitRead` -> `UNIT_READ`, as serde's SCREAMING_SNAKE_CASE does.
String _code(String variant) => variant
    .replaceAllMapped(RegExp('(?<!^)[A-Z]'), (m) => '_${m[0]}')
    .toUpperCase();

void main() {
  group('backend permission contract', () {
    final source =
        File('../backend/src/models/permissions.rs').readAsStringSync();

    // covers: SC-06-04-09
    test('every backend permission has a label and no label is stale', () {
      final body = RegExp(r'pub enum Permission \{(.*?)\n\}', dotAll: true)
          .firstMatch(source)!
          .group(1)!;
      final codes = RegExp(r'^\s+([A-Z]\w+),', multiLine: true)
          .allMatches(body)
          .map((m) => _code(m[1]!))
          .toSet();
      expect(codes, contains('UNIT_READ'));
      expect(permissionCatalog.keys.toSet(), codes);
    });

    test('locally built sessions hold the same permissions as the server', () {
      final body = source.substring(source.indexOf('fn permissions_for_role'));
      const variants = {
        UserRole.saasAdmin: 'SaasAdmin',
        UserRole.siteManager: 'SiteManager',
        UserRole.homeOwner: 'HomeOwner',
        UserRole.homeResident: 'HomeResident',
        UserRole.auditor: 'Auditor',
        UserRole.accountant: 'Accountant',
      };
      for (final MapEntry(key: role, value: variant) in variants.entries) {
        final list = RegExp('Role::$variant => vec!\\[(.*?)\\]', dotAll: true)
            .firstMatch(body)!
            .group(1)!;
        final codes = RegExp(r'Permission::(\w+)')
            .allMatches(list)
            .map((m) => _code(m[1]!))
            .toSet();
        expect(
          permissionScopesFor(role).map((p) => p.code).toSet(),
          codes,
          reason: variant,
        );
      }
    });
  });

  // covers: SC-06-04-09
  testWidgets('manager groups start collapsed and open to plain labels',
      (tester) async {
    await _pump(
      tester,
      PermissionsPage(session: _session(UserRole.siteManager)),
    );

    expect(find.text('Geçerli olduğu yer: Begonya Sitesi'), findsOneWidget);
    expect(find.text('Kişiler ve daireler (7)'), findsOneWidget);
    expect(find.text('Kişi listesini dışa aktarma'), findsNothing);

    await tester.tap(find.text('Kişiler ve daireler (7)'));
    await tester.pumpAndSettle();
    expect(find.text('Kişi listesini dışa aktarma'), findsOneWidget);
    expect(find.text('Ek doğrulama'), findsNWidgets(2));
    expect(find.textContaining(RegExp('[A-Z]+_[A-Z]+')), findsNothing);
  });

  testWidgets('short lists start open and state the limit once',
      (tester) async {
    await _pump(
      tester,
      PermissionsPage(session: _session(UserRole.homeResident)),
    );
    expect(find.text('Aidatı çevrimiçi ödeme'), findsOneWidget);
    expect(find.text('Geçerli olduğu yer: A Blok D:1'), findsOneWidget);
    expect(
      find.text('Diğer dairelerin bilgilerini göremezsiniz.'),
      findsOneWidget,
    );
  });

  testWidgets('unknown codes are never shown raw', (tester) async {
    await _pump(
      tester,
      PermissionsPage(
        session: _session(
          UserRole.homeResident,
          permissions: PermissionScope.granted(['UNIT_PAY', 'NEW_A', 'NEW_B']),
        ),
      ),
    );
    expect(find.text('Diğer yetki'), findsOneWidget);
    expect(find.textContaining('NEW_'), findsNothing);
  });

  test('malformed server entries grant nothing and do not throw', () {
    final scopes = PermissionScope.granted(['UNIT_PAY', null, 7]);
    expect(scopes.map((p) => p.code), ['UNIT_PAY']);
  });

  testWidgets('group rows line up with the group title', (tester) async {
    await _pump(
      tester,
      PermissionsPage(session: _session(UserRole.homeResident)),
    );
    expect(
      tester.getTopLeft(find.text('Aidatı çevrimiçi ödeme')).dx,
      tester.getTopLeft(find.text('Aidat ve ödemeler (2)')).dx,
    );
  });

  testWidgets('a session without permissions says so', (tester) async {
    await _pump(
      tester,
      PermissionsPage(
        session: _session(UserRole.homeResident, permissions: const []),
      ),
    );
    expect(find.text('Hesabınıza tanımlı yetki bulunmuyor.'), findsOneWidget);
  });

  testWidgets('fits a phone at 2x text in both themes', (tester) async {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      await _pump(
        tester,
        PermissionsPage(session: _session(UserRole.saasAdmin)),
        textScale: 2,
        theme: theme,
      );
      expect(tester.takeException(), isNull);
    }
  });

  // covers: SC-06-04-09
  testWidgets('profile shows a summary row that opens the page',
      (tester) async {
    final controller = DashboardController(startAuthenticated: true);
    addTearDown(controller.dispose);
    await _pump(tester, ProfileRoleSheet(controller: controller));

    expect(find.byType(ExpansionTile), findsNothing);
    // Already signed in: no sign-in options.
    expect(find.text('Google Hesabı ile Giriş Yap'), findsNothing);
    expect(find.text('Şifre ile Giriş Yap'), findsNothing);
    expect(
      find.text(permissionSummaryFor(controller.userRole)),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const Key('btn_my_permissions')));
    await tester.tap(find.byKey(const Key('btn_my_permissions')));
    await tester.pumpAndSettle();
    expect(find.byType(PermissionsPage), findsOneWidget);
  });

  // covers: SC-03-02-91
  testWidgets('the platform admin sign-out question is Turkish', (
    tester,
  ) async {
    final controller = DashboardController(isTestMode: true);
    addTearDown(controller.dispose);
    await controller.loginWithPassword(
      'admin@sitepulse.test',
      'password',
      targetRole: UserRole.saasAdmin,
    );
    await _pump(tester, ProfileRoleSheet(controller: controller));
    final logout = find.byKey(const Key('btn_logout'));
    await tester.ensureVisible(logout);
    await tester.pumpAndSettle();
    await tester.tap(logout);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Platform yöneticisi oturumu kapatılacak'),
      findsOneWidget,
    );
  });
}
