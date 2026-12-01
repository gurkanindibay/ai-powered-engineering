import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../domain/models/auth_models.dart';
import '../../domain/models/dues_models.dart';
import '../../l10n/app_strings.dart';
import '../design_system/money_formatter.dart';
import '../design_system/sp_feedback.dart';
import '../theme/app_theme.dart';
import '../../testing/test_id.dart';
import '../dashboard/dashboard_controller.dart';
import '../navigation/app_routes.dart';
import 'dev_quick_pick_list.dart';
import 'dev_quick_login_cards.dart';

/// Strictly developer-only quick-login handoff for manual testing and the PM workbench.
///
/// The handoff is a deep link carrying persona credentials in the URL fragment
/// (never the query string, so they cannot reach server logs or the `Referer`
/// header). It is gated by [kShowDevTools] and is structurally impossible in a
/// production/release build: [isProduction] is checked before any test seam, so
/// no override can enable the handoff there.
class DevQuickLoginGate {
  const DevQuickLoginGate._();

  /// Production/release builds, where the handoff must never run.
  ///
  /// The real build marker wins over the test seam, so no override can make a
  /// release/product build look like a development one.
  static bool get isProduction =>
      kReleaseMode ||
      const bool.fromEnvironment('dart.vm.product') ||
      (debugProductionOverride ?? false);

  /// Whether the environment permits the developer handoff at all.
  static bool get isEnabled => !isProduction && kShowDevTools;

  /// Test seams only. [debugProductionOverride] simulates a production build so a
  /// test can prove [allowed] stays false there; [debugEnabledOverride] simulates
  /// a debug build without dev tools. Neither can enable the handoff in production.
  @visibleForTesting
  static bool? debugEnabledOverride;

  @visibleForTesting
  static bool? debugProductionOverride;

  /// Effective gate: always false in production, otherwise [debugEnabledOverride]
  /// when a test set it, else [isEnabled].
  static bool get allowed =>
      !isProduction && (debugEnabledOverride ?? isEnabled);

  /// Attempts a developer quick-login handoff from an incoming [uri].
  ///
  /// Returns the target tab index if login succeeded, or null if not handled or rejected.
  static Future<int?> tryHandleQuickLogin({
    required Uri uri,
    required DashboardController controller,
  }) async {
    // 1. Guardrail: dev quick-login is strictly rejected in production / release builds.
    if (!allowed) {
      return null;
    }

    // 2. Read handoff parameters from the URL fragment only. A query string would
    //    send the persona password to the web server, its access log and any
    //    `Referer`, so a hand-made `?password=...` link is deliberately ignored.
    final params = _fragmentParams(uri);
    final isQuickLogin =
        uri.path == AppRoutes.quickLogin ||
        _fragmentPath(uri) == AppRoutes.quickLogin ||
        params['quick_login'] == 'true' ||
        params.containsKey('quick_login_email') ||
        (params.containsKey('email') && params.containsKey('password'));

    if (!isQuickLogin) {
      return null;
    }

    final email = (params['email'] ?? params['quick_login_email'])?.trim();
    final password = params['password'] ?? params['quick_login_password'] ?? '';

    if (email == null || email.isEmpty) {
      return null;
    }

    // 3. Resolve the persona role and landing path before signing in, so the
    //    manager-only admin path is never set on a resident or admin session.
    final targetPath = params['target'];
    final targetRole = _parseRole(params['role']);
    final adminPath = _adminPathFor(targetRole, targetPath);

    final success = await controller.loginWithPassword(
      email,
      password,
      targetRole: targetRole,
      adminPath: adminPath,
    );

    if (!success) {
      return null;
    }

    // 4. Resolve destination tab
    if (targetPath != null && targetPath.isNotEmpty) {
      final targetUri = Uri.tryParse(targetPath);
      if (targetUri != null) {
        final resolved = AppRoutes.resolve(controller, targetUri);
        if (resolved != null) return resolved;
      }
    }

    return 0;
  }

  /// Parses the optional `role` parameter, tolerating an unknown value instead of
  /// throwing: the URL is untrusted input and must never break navigation.
  static UserRole? _parseRole(String? rawRole) {
    if (rawRole == null || rawRole.trim().isEmpty) return null;
    try {
      return UserRole.fromApi(rawRole.trim().toUpperCase());
    } on FormatException {
      return null;
    }
  }

  /// Picks the manager landing path; other roles keep the controller default.
  static SiteAdminActivePath? _adminPathFor(
    UserRole? role,
    String? targetPath,
  ) {
    final isManager = role == null || role == UserRole.siteManager;
    if (!isManager) return null;
    return targetPath != null && targetPath.contains('my-flat')
        ? SiteAdminActivePath.myFlatOwner
        : SiteAdminActivePath.managerCockpit;
  }

  /// The route path inside a hash fragment, e.g. `/#/quick-login?...` → `/quick-login`.
  static String? _fragmentPath(Uri uri) {
    final fragment = uri.fragment;
    if (fragment.isEmpty) return null;
    final queryIndex = fragment.indexOf('?');
    final path = queryIndex >= 0 ? fragment.substring(0, queryIndex) : fragment;
    return path.isEmpty ? null : path;
  }

  /// Parses handoff parameters from the URL fragment only.
  ///
  /// Query-string credentials are intentionally not read: they reach the dev web
  /// server, its access log and any `Referer` header.
  static Map<String, String> _fragmentParams(Uri uri) {
    final fragment = uri.fragment;
    if (fragment.isEmpty) return const {};
    final queryIndex = fragment.indexOf('?');
    final rawQuery = queryIndex >= 0
        ? fragment.substring(queryIndex + 1)
        : fragment;
    if (rawQuery.isEmpty) return const {};
    try {
      return Uri.splitQueryString(rawQuery);
    } on FormatException {
      // A malformed fragment is ignored; the request is simply not a handoff.
      return const {};
    }
  }
}

/// Demo personas and one-tap sign-in shortcuts shown under the sign-in form.
///
/// Built only when [kShowDevTools] or the controller's test mode is on, so a
/// production build has the plain email and password form and nothing else.
class DevQuickLoginPanel extends StatefulWidget {
  final DashboardController controller;

  /// Fills the shared sign-in form; a null password leaves that field as is.
  final void Function(String email, String? password) onPrefill;

  const DevQuickLoginPanel({
    super.key,
    required this.controller,
    required this.onPrefill,
  });

  /// Whether this build may offer demo sign-in shortcuts at all.
  static bool isAvailable(DashboardController controller) =>
      kShowDevTools || controller.isTestMode;

  @override
  State<DevQuickLoginPanel> createState() => _DevQuickLoginPanelState();
}

class _DevQuickLoginPanelState extends State<DevQuickLoginPanel> {
  SiteAdminActivePath _selectedAdminPath = SiteAdminActivePath.managerCockpit;
  late bool _expanded;
  bool _seeding = false;

  @override
  void initState() {
    super.initState();
    _expanded = widget.controller.isTestMode;
    // Fetch dev accounts from the live backend's Development-gated endpoint.
    if (!widget.controller.isTestMode) {
      widget.controller.fetchDevUsers();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        testId(
          'btn_toggle_dev_quick_login',
          TextButton.icon(
            key: const Key('btn_toggle_dev_quick_login'),
            onPressed: () => setState(() => _expanded = !_expanded),
            icon: Icon(
              _expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
              size: 18,
            ),
            label: const Text('Test Kullanıcıları ile Hızlı Giriş'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primaryText(context),
              minimumSize: const Size.fromHeight(kMinTouchTarget),
            ),
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 12),
          _buildShortcuts(context),
        ],
      ],
    );
  }

  Widget _buildShortcuts(BuildContext context) {
    final pHo = widget.controller.provisionedHomeOwner;
    final pCred = widget.controller.provisionedCredentials;
    final homeOwners = widget.controller.homeOwners;
    final flats = widget.controller.flatsList;
    final sites = widget.controller.saasSites;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (pHo != null) ...[
          DevProvisionedHomeOwnerCard(
            controller: widget.controller,
            account: pHo,
            onPrefill: widget.onPrefill,
          ),
          const SizedBox(height: 14),
        ],
        if (pCred != null) ...[
          DevProvisionedSiteCard(
            controller: widget.controller,
            account: pCred,
            adminPath: _selectedAdminPath,
            onPrefill: widget.onPrefill,
          ),
          const SizedBox(height: 14),
        ],
        if (widget.controller.isTestMode) ...[
          // 1. Platform admin card
          _buildPersonaCard(
            title: AppStrings.platformAdministration,
            subtitle: 'Platform geneli tüm siteleri yönetme, yeni site açılışı ve geçici şifre yenileme',
            name: AppStrings.platformAdmin,
            email: 'admin@sitepulse.io',
            badgeText: 'Platform Geneli',
            badgeColor: AppColors.accentPurple,
            icon: Icons.hub,
            buttonText: AppStrings.enterPlatformPanel,
            onLogin: () => widget.controller.loginAs(role: UserRole.saasAdmin),
          ),

          const SizedBox(height: 14),

          // 2. Site Manager Card with Path Selector
          _buildSiteManagerCard(),

          const SizedBox(height: 14),

          // 3. Home Owner Card
          _buildPersonaCard(
            title: 'Kat Maliki (Ev Sahibi)',
            subtitle: 'A Blok D:14 aidat ödemesi, sanal IBAN ile FAST, hane davet linki üretme',
            name: 'Ahmet Yılmaz',
            email: 'ahmet.yilmaz@begonya.com',
            badgeText: 'A Blok D:14',
            badgeColor: AppColors.accentGreen,
            icon: Icons.home,
            buttonText: 'Kat Maliki Olarak Gir',
            onLogin: () => widget.controller.loginAs(role: UserRole.homeOwner),
          ),

          const SizedBox(height: 14),

          // 4. Home Resident Card
          _buildPersonaCard(
            title: 'Ev Sakini (Aile / Kiracı)',
            subtitle: 'A Blok D:14 aidat görüntüleme ve kredi kartı ile ödeme (yönetim ve davet yetkileri kısıtlı)',
            name: 'Zeynep Yılmaz',
            email: 'zeynep.yilmaz@gmail.com',
            badgeText: 'A Blok D:14 (Kısıtlı)',
            badgeColor: AppColors.accentOrange,
            icon: Icons.person_outline,
            buttonText: 'Ev Sakini Olarak Gir',
            onLogin: () =>
                widget.controller.loginAs(role: UserRole.homeResident),
          ),
          const SizedBox(height: 14),
        ],
        if (sites.isNotEmpty) ...[
          _buildDynamicSitesList(sites),
          const SizedBox(height: 14),
        ],
        if (homeOwners.isNotEmpty)
          _buildDynamicHomeOwnersList(homeOwners)
        else if (flats.isNotEmpty && pHo == null)
          _buildDynamicFlatsList(flats),
        if (!widget.controller.isTestMode) ...[
          _buildLiveDevUsersSection(context),
        ],
      ],
    );
  }

  Widget _buildLiveDevUsersSection(BuildContext context) {
    final devUsers = widget.controller.devUsers;
    final loaded = widget.controller.devUsersLoaded;

    if (!loaded) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    final hasSiteUsers = devUsers.any(
      (u) => u.role == UserRole.siteManager || u.role == UserRole.homeOwner,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (devUsers.isNotEmpty)
          DevQuickPickList(
            title: 'Kayıtlı Test Kullanıcıları (Hızlı Giriş):',
            items: [
              for (final user in devUsers)
                DevQuickPick(
                  title: '${user.fullName} — ${user.role.displayName}',
                  subtitle: user.siteName.isNotEmpty
                      ? '${user.email} • ${user.siteName}'
                      : user.email,
                  actionLabel: 'Giriş Yap',
                  color: _colorForRole(user.role),
                  onSelected: () async {
                    widget.onPrefill(user.email, null);
                    final ok = await widget.controller.devLogin(
                      user.email,
                      adminPath: _selectedAdminPath,
                    );
                    if (!ok && context.mounted) {
                      final message = widget.controller.authMessage;
                      SpToast.error(
                        context,
                        (message != null && message.isNotEmpty)
                            ? message
                            : '${user.email} ile giriş yapılamadı.',
                      );
                    }
                  },
                ),
            ],
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Henüz test kullanıcısı bulunamadı. Örnek verileri yükleyebilir veya yukarıdaki formdan giriş yapabilirsiniz.',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
              ),
            ),
          ),
        if (!hasSiteUsers) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _seeding
                ? null
                : () async {
                    setState(() => _seeding = true);
                    final ok = await widget.controller
                        .seedTestDataForDevQuickLogin();
                    if (mounted) {
                      setState(() => _seeding = false);
                      if (!ok) {
                        SpToast.error(
                          this.context,
                          'Örnek test verileri yüklenemedi.',
                        );
                      }
                    }
                  },
            icon: const Icon(Icons.auto_fix_high, size: 16),
            label: Text(
              _seeding
                  ? 'Test Verileri Yükleniyor...'
                  : 'Örnek Test Kullanıcılarını Yükle (Begonya Sitesi)',
            ),
          ),
        ],
      ],
    );
  }

  Color _colorForRole(UserRole role) => switch (role) {
        UserRole.saasAdmin => AppColors.accentPurple,
        UserRole.siteManager => AppColors.accentCyan,
        UserRole.homeOwner => AppColors.accentGreen,
        UserRole.homeResident => AppColors.accentOrange,
        UserRole.auditor => AppColors.accentCyan,
      };

  Widget _buildDynamicHomeOwnersList(List<HomeOwnerItem> homeOwners) {
    return DevQuickPickList(
      title: 'Kayıtlı Kat Malikleri (Hızlı Seçim):',
      items: [
        for (final ho in homeOwners.take(4))
          DevQuickPick(
            title: '${ho.block} D:${ho.unitNo} - ${ho.ownerFullName}',
            subtitle: ho.email,
            actionLabel: 'Seç ve Gir',
            color: AppColors.accentGreen,
            onSelected: () {
              widget.onPrefill(ho.email, null);
              widget.controller.loginAsHomeOwner(ho);
            },
          ),
      ],
    );
  }

  Widget _buildDynamicFlatsList(List<FlatPaymentStatus> flats) {
    return DevQuickPickList(
      title: 'Kayıtlı Daireler (Hızlı Seçim):',
      items: [
        for (final f in flats.take(4))
          DevQuickPick(
            title: '${f.block} D:${f.unitNo} - ${f.residentName}',
            subtitle: 'Aylık Aidat: ${formatTry(f.amountDue)}',
            actionLabel: 'Seç ve Gir',
            color: AppColors.accentGreen,
            onSelected: () {
              widget.controller.attachActiveUnitForUser(
                email: f.residentName,
                unitId: f.id,
              );
              widget.controller.loginAs(role: UserRole.homeOwner);
            },
          ),
      ],
    );
  }

  Widget _buildDynamicSitesList(List<TenantSiteItem> sites) {
    return DevQuickPickList(
      title: 'Yönetilen Siteler (Hızlı Seçim):',
      items: [
        for (final site in sites.take(4))
          DevQuickPick(
            title: site.name,
            subtitle: 'Yönetici: ${site.adminName} (${site.adminEmail})',
            actionLabel: 'Yönetici Seç',
            color: AppColors.accentCyan,
            onSelected: () => _selectSiteAdmin(site),
          ),
      ],
    );
  }

  void _selectSiteAdmin(TenantSiteItem site) {
    final pCred = widget.controller.provisionedCredentials;
    final isProvisioned =
        pCred != null &&
        (pCred.siteId == site.id ||
            pCred.adminEmail.toLowerCase() == site.adminEmail.toLowerCase());
    widget.onPrefill(
      site.adminEmail,
      isProvisioned ? pCred.temporaryPassword : null,
    );
    SpToast.info(
      context,
      '${site.name} yöneticisi (${site.adminEmail}) seçildi. Lütfen şifrenizi giriniz.',
    );
  }

  Widget _buildAdminPathSelector(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.alt_route,
                size: 14,
                color: AppColors.accentCyan,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Giriş Yolu Seçimi (Yönetici aynı zamanda kat malikidir):',
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Option A: Manager Cockpit
          InkWell(
            // The labelled Radio inside is the one accessible control.
            excludeFromSemantics: true,
            onTap: () {
              setState(() {
                _selectedAdminPath = SiteAdminActivePath.managerCockpit;
              });
            },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _selectedAdminPath == SiteAdminActivePath.managerCockpit
                    ? AppColors.accentCyan.withValues(alpha: 0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color:
                      _selectedAdminPath == SiteAdminActivePath.managerCockpit
                      ? AppColors.accentCyan
                      : AppColors.border(context),
                ),
              ),
              child: Row(
                children: [
                  Semantics(
                    label: 'Site Yönetim Paneli',
                    child: Radio<SiteAdminActivePath>(
                      value: SiteAdminActivePath.managerCockpit,
                      groupValue: _selectedAdminPath,
                      activeColor: AppColors.accentCyan,
                      onChanged: (val) {
                        if (val != null)
                          setState(() => _selectedAdminPath = val);
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Site Yönetim Paneli',
                          style: TextStyle(
                            color: AppColors.textPrimary(context),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Site genel tahsilat, sakin onayları ve blok yönetimi',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 6),

          // Option B: My Flat (House Owner)
          InkWell(
            // The labelled Radio inside is the one accessible control.
            excludeFromSemantics: true,
            onTap: () {
              setState(() {
                _selectedAdminPath = SiteAdminActivePath.myFlatOwner;
              });
            },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _selectedAdminPath == SiteAdminActivePath.myFlatOwner
                    ? AppColors.accentCyan.withValues(alpha: 0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _selectedAdminPath == SiteAdminActivePath.myFlatOwner
                      ? AppColors.accentCyan
                      : AppColors.border(context),
                ),
              ),
              child: Row(
                children: [
                  Semantics(
                    label: 'Kendi Dairem (Kat Maliki)',
                    child: Radio<SiteAdminActivePath>(
                      value: SiteAdminActivePath.myFlatOwner,
                      groupValue: _selectedAdminPath,
                      activeColor: AppColors.accentCyan,
                      onChanged: (val) {
                        if (val != null)
                          setState(() => _selectedAdminPath = val);
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Kendi Dairem (Kat Maliki)',
                          style: TextStyle(
                            color: AppColors.textPrimary(context),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'B Blok D:1 yönetici dairesi aidat ödemesi, sanal IBAN ve hane yönetimi',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonaHeader({
    required String title,
    required String name,
    required IconData icon,
    required String badgeText,
    required Color badgeColor,
    required Color badgeTextColor,
  }) {
    // A Wrap, not a Row: on narrow screens or large text the badge moves to its
    // own line instead of squeezing the title and name.
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: badgeColor, size: 18),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      name,
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
            ),
            child: Text(
              badgeText,
              style: TextStyle(
                color: badgeTextColor,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonaCard({
    required String title,
    required String subtitle,
    required String name,
    required String email,
    required String badgeText,
    required Color badgeColor,
    required IconData icon,
    required String buttonText,
    required VoidCallback onLogin,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPersonaHeader(
            title: title,
            name: name,
            icon: icon,
            badgeText: badgeText,
            badgeColor: badgeColor,
            badgeTextColor: AppColors.accentText(context, badgeColor),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onLogin,
              style: ElevatedButton.styleFrom(
                backgroundColor: badgeColor.withValues(alpha: 0.15),
                foregroundColor: AppColors.accentText(context, badgeColor),
                elevation: 0,
                side: BorderSide(color: badgeColor.withValues(alpha: 0.4)),
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                buttonText,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSiteManagerCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.accentCyan.withValues(alpha: 0.6),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPersonaHeader(
            title: 'Site Yöneticisi',
            name: 'Mehmet Demir (mehmet.demir@begonya.com)',
            icon: Icons.admin_panel_settings,
            badgeText: 'Yönetici & Maliki',
            badgeColor: AppColors.accentCyan,
            badgeTextColor: AppColors.primaryText(context),
          ),
          const SizedBox(height: 10),
          _buildAdminPathSelector(context),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                widget.controller.loginAs(
                  role: UserRole.siteManager,
                  adminPath: _selectedAdminPath,
                );
              },
              icon: Icon(
                _selectedAdminPath == SiteAdminActivePath.managerCockpit
                    ? Icons.apartment
                    : Icons.home,
                size: 16,
              ),
              label: Text(
                _selectedAdminPath == SiteAdminActivePath.managerCockpit
                    ? 'Yönetici Paneli ile Başla'
                    : 'Kendi Dairem ile Başla (B Blok D:1)',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryFill,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
