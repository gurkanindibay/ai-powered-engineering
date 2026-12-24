import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/public_registration_models.dart';

import '../dashboard/dashboard_controller.dart';

/// One URL per role and tab, so browser back, reload and bookmarks work on web.
///
/// | Who                         | Tabs (index → path)                                     |
/// | --------------------------- | ------------------------------------------------------- |
/// | Homeowner / resident        | 0 `/resident/home`, 1 `/resident/unit`                  |
/// | Site manager (cockpit)      | 0 `/manager/home`, 1 `/manager/dues`, 2 `/manager/residents`, 3 `/manager/finance` (finance-permitted managers only) |
/// | Site manager (own flat)     | 0 `/manager/my-flat/home`, 1 `/manager/my-flat/unit`    |
/// | SaaS admin                  | 0 `/admin/home`, 1 `/admin/sites`                       |
/// | Auditor (denetçi)           | 0 `/auditor/home`                                       |
///
/// Auditor sub-views have their own URL below `/auditor`, see [auditorView];
/// the SaaS admin site forms have one below `/admin`, see [adminView]; the
/// accountant's pages have one below `/accountant`, see [accountantView].
///
/// Signed-out users are always on `/login`. A signed-in user who still has a
/// temporary password is always on `/change-password`, whatever the role.
class AppRoutes {
  const AppRoutes._();

  static const login = '/login';
  static const quickLogin = '/quick-login';

  /// The only page open to a user who must change a temporary password (STORY-06-06).
  static const changePassword = '/change-password';

  /// Single-use account links sent by email (person module S2/S3/S5).
  static const activate = '/activate';
  static const resetPassword = '/reset-password';
  static const confirmEmail = '/confirm-email';

  /// Public unauthenticated resident self-registration invite links (`/join/...`).
  static const join = '/join';

  static PublicRegistrationRouteTarget? parsePublicRegistration(Uri uri) =>
      PublicRegistrationRouteTarget.tryParse(uri);

  static bool isPublicRegistrationUri(Uri uri) =>
      parsePublicRegistration(uri) != null;

  /// Whether the manager cockpit shows the 4th tab, "Finans Masası". Mirrors the
  /// condition in `DashboardScreen._destinations` and `_buildCurrentTabContent`
  /// (cockpit path, manager access, and `LEDGER_MANAGE_ALL`); keep them in step.
  static bool managerCockpitHasFinanceTab(DashboardController controller) {
    final session = controller.userSession;
    final isManagerCockpit =
        controller.userRole == UserRole.siteManager &&
        (session.hasPermission('SITE_MANAGE') ||
            session.hasPermission('FINANCE_READ')) &&
        controller.siteAdminPath == SiteAdminActivePath.managerCockpit;
    return isManagerCockpit && session.hasPermission('LEDGER_MANAGE_ALL');
  }

  /// Tab path segments for the role/path the controller is in now.
  static List<String> tabSegments(DashboardController controller) {
    switch (controller.userRole) {
      case UserRole.siteManager:
        if (controller.siteAdminPath != SiteAdminActivePath.managerCockpit) {
          return const ['home', 'unit'];
        }
        return managerCockpitHasFinanceTab(controller)
            ? const ['home', 'dues', 'residents', 'finance']
            : const ['home', 'dues', 'residents'];
      case UserRole.saasAdmin:
        return const ['home', 'sites'];
      case UserRole.auditor:
      case UserRole.accountant:
        return const ['home'];
      case UserRole.homeOwner:
      case UserRole.homeResident:
        return const ['home', 'unit'];
    }
  }

  static String _prefix(DashboardController controller) {
    switch (controller.userRole) {
      case UserRole.siteManager:
        return controller.siteAdminPath == SiteAdminActivePath.managerCockpit
            ? '/manager'
            : '/manager/my-flat';
      case UserRole.saasAdmin:
        return '/admin';
      case UserRole.auditor:
        return '/auditor';
      case UserRole.accountant:
        return '/accountant';
      case UserRole.homeOwner:
      case UserRole.homeResident:
        return '/resident';
    }
  }

  /// The URL for [tab] of the signed-in user.
  static Uri pathFor(DashboardController controller, int tab) {
    if (!controller.isAuthenticated) return Uri(path: login);
    final segments = tabSegments(controller);
    final safe = tab >= 0 && tab < segments.length ? tab : 0;
    return Uri(path: '${_prefix(controller)}/${segments[safe]}');
  }

  static const _auditorViews = {
    'ledger',
    'collections',
    'corrections',
    'assembly',
    'analytics',
    'kvkk',
    'vendors',
    'invoice-limit',
  };

  /// The auditor sub-view [uri] names (`ledger`, `periods/<id>`,
  /// `finding/<id>`, ...), or null for the home page and unknown paths.
  static String? auditorView(Uri uri) {
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.length < 2 || parts.first != 'auditor') return null;
    final view = parts.skip(1).join('/');
    final isPeriodPage =
        parts.length == 3 && (parts[1] == 'periods' || parts[1] == 'finding');
    return isPeriodPage || _auditorViews.contains(view) ? view : null;
  }

  /// The accountant sub-view [uri] names (`profile`, `sites/<id>` or
  /// `sites/<id>/finance|year|contacts`), or null for the board.
  static String? accountantView(Uri uri) {
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.length < 2 || parts.first != 'accountant') return null;
    final view = parts.skip(1).join('/');
    if (view == 'profile') return view;
    final isSite = (parts.length == 3 || parts.length == 4) &&
        parts[1] == 'sites' &&
        int.tryParse(parts[2]) != null &&
        (parts.length == 3 ||
            const {'finance', 'year', 'contacts'}.contains(parts[3]));
    return isSite ? view : null;
  }

  /// The sub-view [uri] names: a site form (`sites/new`, `sites/<id>/edit`) or
  /// the management companies (`companies`, `companies/<id>`), or null.
  static String? adminView(Uri uri) {
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.length >= 2 && parts[0] == 'admin' && parts[1] == 'companies') {
      final known = parts.length == 2 ||
          (parts.length == 3 && int.tryParse(parts[2]) != null);
      return known ? parts.skip(1).join('/') : null;
    }
    if (parts.length < 3 || parts[0] != 'admin' || parts[1] != 'sites') {
      return null;
    }
    final isForm = (parts.length == 3 && parts[2] == 'new') ||
        (parts.length == 4 && parts[3] == 'edit');
    return isForm ? parts.skip(1).join('/') : null;
  }

  /// Resolves [uri] for the signed-in user: applies the manager path it names
  /// and returns the tab index, or null when the URL belongs to another role.
  static int? resolve(DashboardController controller, Uri uri) {
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return 0;
    final role = controller.userRole;
    String? tabName;
    switch (parts.first) {
      case 'resident':
        if (role != UserRole.homeOwner && role != UserRole.homeResident)
          return null;
        tabName = parts.length > 1 ? parts[1] : 'home';
      case 'auditor':
        if (role != UserRole.auditor) return null;
        tabName = 'home';
      case 'accountant':
        if (role != UserRole.accountant) return null;
        tabName = 'home';
      case 'admin':
        if (role != UserRole.saasAdmin) return null;
        tabName = parts.length > 1 ? parts[1] : 'home';
      case 'manager':
        if (role != UserRole.siteManager) return null;
        final ownFlat = parts.length > 1 && parts[1] == 'my-flat';
        final wanted = ownFlat
            ? SiteAdminActivePath.myFlatOwner
            : SiteAdminActivePath.managerCockpit;
        if (controller.siteAdminPath != wanted)
          controller.setSiteAdminPath(wanted);
        final rest = parts.skip(ownFlat ? 2 : 1).toList();
        tabName = rest.isEmpty ? 'home' : rest.first;
      default:
        return null;
    }
    final index = tabSegments(controller).indexOf(tabName);
    return index < 0 ? 0 : index;
  }
}
