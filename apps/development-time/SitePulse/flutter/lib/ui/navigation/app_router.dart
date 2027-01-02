import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/repositories/public_registration_repository.dart';

import '../design_system/sp_feedback.dart';
import '../../l10n/app_strings.dart';
import '../auth/account_link_screen.dart';
import '../auth/dev_quick_login.dart';
import '../auth/force_password_change_screen.dart';
import '../auth/login_screen.dart';
import '../components/reload_on_return.dart';
import '../dashboard/dashboard_controller.dart';
import '../dashboard/dashboard_screen.dart';
import '../features/registration/views/public_registration_screen.dart';
import 'app_routes.dart';
import 'sub_view.dart';

/// Parses browser URLs into [Uri]s and back (no transformation needed).
class AppRouteParser extends RouteInformationParser<Uri> {
  const AppRouteParser();

  @override
  Future<Uri> parseRouteInformation(RouteInformation routeInformation) async =>
      routeInformation.uri;

  @override
  RouteInformation restoreRouteInformation(Uri configuration) =>
      RouteInformation(uri: configuration);
}

/// Owns the current tab and keeps it in sync with the URL.
///
/// * Signed out: always `/login`. A deep link opened while signed out is
///   remembered and applied right after login.
/// * Signed in: the URL names the role path and tab (see [AppRoutes]); a URL
///   that belongs to another role falls back to that user's home tab.
/// * Signed in with a temporary password (any role): only
///   `/change-password` is shown, with no dashboard behind it. A URL opened
///   meanwhile is remembered and applied once the password is changed.
class AppRouterDelegate extends RouterDelegate<Uri>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<Uri> {
  final DashboardController controller;
  final PublicRegistrationRepository? publicRegistrationRepository;
  final Uri Function()? initialBrowserUriProvider;

  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  int _tab = 0;

  /// The auditor, accountant or SaaS admin sub-view below the role path, part of the URL.
  final ValueNotifier<String?> auditorView = ValueNotifier<String?>(null);
  Uri? _pendingDeepLink;
  bool _pendingFromExpiredSession = false;
  bool _consumedInitialBrowserRoute = false;

  /// An activation or email-confirmation link being handled; shown above everything else.
  Uri? _accountLink;

  /// A public `/join/...` invitation link being handled without requiring login.
  Uri? _publicRegistrationUri;

  // Page identity for the Navigator, not an automation target. testid-lint: ignore
  static const _accountLinkPageKey = ValueKey('account-link');
  // Page identity for the Navigator, not an automation target. testid-lint: ignore
  static const _publicRegistrationPageKey = ValueKey('public-registration');
  bool _wasAuthenticated;
  bool _wasPasswordChangeRequired;
  Object? _sessionIdentity;

  AppRouterDelegate(
    this.controller, {
    this.publicRegistrationRepository,
    this.initialBrowserUriProvider,
  })
    : _wasAuthenticated = controller.isAuthenticated,
      _wasPasswordChangeRequired = controller.requiresPasswordChange,
      _sessionIdentity = controller.isAuthenticated
          ? (controller.userRole, controller.siteAdminPath)
          : null {
    controller.addListener(_onControllerChanged);
    auditorView.addListener(notifyListeners);
  }

  int get tab => _tab;

  @override
  void dispose() {
    controller.removeListener(_onControllerChanged);
    auditorView.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final previousAuthenticated = _wasAuthenticated;
    final previousMustChange = _wasPasswordChangeRequired;
    final previousIdentity = _sessionIdentity;
    final previousTab = _tab;
    final previousAccountLink = _accountLink;
    final previousPublicRegistration = _publicRegistrationUri;

    final authenticated = controller.isAuthenticated;
    final mustChange = controller.requiresPasswordChange;
    final identity = authenticated
        ? (controller.userRole, controller.siteAdminPath)
        : null;
    final unlocked =
        authenticated &&
        !mustChange &&
        (!_wasAuthenticated || _wasPasswordChangeRequired);
    if (unlocked) {
      // Signed in, or just replaced a temporary password: open the remembered link.
      _tab = 0;
      final link = _pendingDeepLink;
      _pendingDeepLink = null;
      if (link != null) _tab = AppRoutes.resolve(controller, link) ?? 0;
      _showAuditorView(link);
      if (!_pendingFromExpiredSession) _noticeRestricted(link);
      _pendingFromExpiredSession = false;
    } else if (authenticated && mustChange) {
      _tab = 0;
    } else if (!authenticated && _wasAuthenticated) {
      _tab = 0;
      _pendingDeepLink = null;
      auditorView.value = null;
      final context = navigatorKey.currentContext;
      if (context != null) {
        ScaffoldMessenger.maybeOf(context)?.clearMaterialBanners();
      }
    } else if (identity != _sessionIdentity && _sessionIdentity != null) {
      // Role or manager path changed: tabs differ, so start again on Home.
      _tab = 0;
      auditorView.value = null;
    }
    final nextIdentity = authenticated
        ? (controller.userRole, controller.siteAdminPath)
        : null;
    _wasAuthenticated = authenticated;
    _wasPasswordChangeRequired = mustChange;
    _sessionIdentity = nextIdentity;

    if (authenticated != previousAuthenticated ||
        mustChange != previousMustChange ||
        nextIdentity != previousIdentity ||
        _tab != previousTab ||
        _accountLink != previousAccountLink ||
        _publicRegistrationUri != previousPublicRegistration) {
      notifyListeners();
    }
  }

  final _staleFeedbackObserver = StaleFeedbackObserver();

  void selectTab(int index) {
    if (_tab == index) return;
    final context = navigatorKey.currentContext;
    clearFeedback(context == null ? null : ScaffoldMessenger.maybeOf(context));
    _tab = index;
    notifyListeners();
  }

  @override
  Uri get currentConfiguration =>
      _publicRegistrationUri ??
      _accountLink ??
      (controller.requiresPasswordChange
          ? Uri(path: AppRoutes.changePassword)
          : _signedInPath);

  Uri get _signedInPath {
    final view = auditorView.value;
    if (view != null && controller.isAuthenticated) {
      if (controller.userRole == UserRole.auditor) {
        return Uri(path: '/auditor/$view');
      }
      if (controller.userRole == UserRole.saasAdmin) {
        return Uri(path: '/admin/$view');
      }
      if (controller.userRole == UserRole.accountant) {
        return Uri(path: '/accountant/$view');
      }
    }
    return AppRoutes.pathFor(controller, _tab);
  }

  /// Applies the sub-view [link] names, closing a page it left behind.
  void _showAuditorView(Uri? link) {
    final view = link == null
        ? null
        : switch (controller.userRole) {
            UserRole.auditor => AppRoutes.auditorView(link),
            UserRole.saasAdmin => AppRoutes.adminView(link),
            UserRole.accountant => AppRoutes.accountantView(link),
            _ => null,
          };
    final old = auditorView.value;
    if (view == old) return;
    // A deeper URL keeps the open pages; its parent URL closes only the last.
    if (old != null && !(view?.startsWith('$old/') ?? false)) {
      if (view != null && old.startsWith('$view/')) {
        navigatorKey.currentState?.pop();
      } else {
        navigatorKey.currentState?.popUntil((route) => route.settings is Page);
      }
    }
    auditorView.value = view;
  }

  /// Tells an auditor why a manager or admin URL led back to their own page.
  void _noticeRestricted(Uri? link) {
    if (link == null || controller.userRole != UserRole.auditor) return;
    final first = link.pathSegments.where((s) => s.isNotEmpty).firstOrNull;
    if (first != 'manager' && first != 'admin') return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      // A banner, not a toast: the sign-in toast would replace a second toast.
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentMaterialBanner()
        ..showMaterialBanner(
          MaterialBanner(
            content: const Text(AppStrings.auditorRestrictedPage),
            actions: [
              TextButton(
                onPressed: messenger.hideCurrentMaterialBanner,
                child: const Text(AppStrings.ok),
              ),
            ],
          ),
        );
    });
  }

  void _closeAccountLink() {
    _accountLink = null;
    notifyListeners();
  }

  void _closePublicRegistration() {
    if (_publicRegistrationUri == null) return;
    _publicRegistrationUri = null;
    notifyListeners();
  }

  /// Returns [uri] when it is a safe relative in-app route suitable as a
  /// post-login return target, or null otherwise.
  static Uri? safeReturnTarget(Uri uri) {
    if (uri.hasScheme || uri.hasAuthority) return null;
    final path = uri.path;
    if (path.isEmpty || path == '/' || !path.startsWith('/') || path.startsWith('//')) {
      return null;
    }
    if (path == AppRoutes.login ||
        path == AppRoutes.quickLogin ||
        path == AppRoutes.changePassword) {
      return null;
    }
    return uri;
  }

  Uri _resolveInitialBrowserPathIfNeeded(Uri configuration) {
    if (_consumedInitialBrowserRoute) return configuration;
    _consumedInitialBrowserRoute = true;
    final isRootFallback =
        (configuration.path.isEmpty || configuration.path == '/') &&
        configuration.queryParameters.isEmpty &&
        configuration.fragment.isEmpty;
    if (!isRootFallback) return configuration;
    final browserUri = (initialBrowserUriProvider ?? () => Uri.base)();
    if (AppRoutes.isPublicRegistrationUri(browserUri)) {
      return Uri(
        path: browserUri.path,
        queryParameters: browserUri.queryParameters.isEmpty
            ? null
            : browserUri.queryParameters,
      );
    }
    if (browserUri.fragment.startsWith('/')) {
      final parsed = Uri.tryParse(browserUri.fragment);
      if (parsed != null) {
        final safe = safeReturnTarget(parsed);
        if (safe != null) return safe;
      }
    }
    return safeReturnTarget(browserUri) ?? configuration;
  }

  @override
  Future<void> setNewRoutePath(Uri configuration) async {
    final effective = _resolveInitialBrowserPathIfNeeded(configuration);
    if (AppRoutes.isPublicRegistrationUri(effective)) {
      _accountLink = null;
      _publicRegistrationUri = effective;
      notifyListeners();
      return;
    }
    if (effective.path == AppRoutes.activate ||
        effective.path == AppRoutes.confirmEmail ||
        effective.path == AppRoutes.resetPassword) {
      _publicRegistrationUri = null;
      _accountLink = effective;
      notifyListeners();
      return;
    }
    _publicRegistrationUri = null;
    if (!controller.isAuthenticated) {
      final quickLoginTab = await DevQuickLoginGate.tryHandleQuickLogin(
        uri: effective,
        controller: controller,
      );
      if (quickLoginTab != null) {
        _tab = quickLoginTab;
        // The handoff fully replaces any earlier deep link, and the rebuild reports
        // the clean tab URL, so credential parameters leave the address bar.
        _pendingDeepLink = null;
        _sessionIdentity = (controller.userRole, controller.siteAdminPath);
        notifyListeners();
        return;
      }

      final isLogin =
          effective.path == AppRoutes.login ||
          effective.path == AppRoutes.quickLogin ||
          effective.path == AppRoutes.changePassword ||
          effective.path == '/' ||
          effective.path.isEmpty;
      if (!isLogin) {
        _pendingDeepLink = safeReturnTarget(effective);
        _pendingFromExpiredSession = controller.authSessionStore.sessionNotice != null;
      } else if (controller.authSessionStore.sessionNotice == null) {
        _pendingDeepLink = null;
        _pendingFromExpiredSession = false;
      }
      notifyListeners();
      return;
    }
    if (controller.requiresPasswordChange) {
      // Nothing opens before the password is changed; keep the link for afterwards.
      if (effective.path != AppRoutes.changePassword)
        _pendingDeepLink = effective;
      notifyListeners();
      return;
    }
    final tab = AppRoutes.resolve(controller, effective);
    // A URL of another role redirects home: close pages pushed on top of it.
    if (tab == null) {
      navigatorKey.currentState?.popUntil((route) => route.settings is Page);
    }
    _tab = tab ?? 0;
    _showAuditorView(effective);
    _noticeRestricted(effective);
    _sessionIdentity = (controller.userRole, controller.siteAdminPath);
    notifyListeners();
  }

  Widget _withSubViews(Widget child) =>
      controller.userRole == UserRole.auditor ||
          controller.userRole == UserRole.saasAdmin ||
          controller.userRole == UserRole.accountant
      ? SubViewScope(view: auditorView, child: child)
      : child;

  @override
  Widget build(BuildContext context) {
    final signedIn = controller.isAuthenticated;
    final publicRegistrationTarget = _publicRegistrationUri == null
        ? null
        : AppRoutes.parsePublicRegistration(_publicRegistrationUri!);
    return Navigator(
      key: navigatorKey,
      observers: [reloadRouteObserver, _staleFeedbackObserver],
      pages: [
        if (signedIn && controller.requiresPasswordChange)
          MaterialPage<void>(
            // Page identity for the Navigator, not an automation target. testid-lint: ignore
            key: const ValueKey('force-password-change'),
            child: ForcePasswordChangeScreen(controller: controller),
          )
        else if (signedIn)
          MaterialPage<void>(
            // Page identity for the Navigator, not an automation target. testid-lint: ignore
            key: const ValueKey('dashboard'),
            child: _withSubViews(
              DashboardScreen(
                controller: controller,
                selectedTab: _tab,
                onTabSelected: selectTab,
              ),
            ),
          )
        else
          MaterialPage<void>(
            // Page identity for the Navigator, not an automation target. testid-lint: ignore
            key: const ValueKey('login'),
            child: LoginScreen(controller: controller),
          ),
        if (_accountLink != null)
          MaterialPage<void>(
            key: _accountLinkPageKey,
            child: AccountLinkScreen(
              key: ValueKey((_accountLink!.path, _accountLink!.queryParameters['token'])),
              kind: _accountLink!.path == AppRoutes.activate
                  ? AccountLinkKind.activate
                  : _accountLink!.path == AppRoutes.resetPassword
                  ? AccountLinkKind.resetPassword
                  : AccountLinkKind.confirmEmail,
              token: _accountLink!.queryParameters['token'] ?? '',
              onDone: _closeAccountLink,
            ),
          ),
        if (publicRegistrationTarget != null)
          MaterialPage<void>(
            key: _publicRegistrationPageKey,
            child: PublicRegistrationScreen(
              target: publicRegistrationTarget,
              onDone: _closePublicRegistration,
              repository: publicRegistrationRepository,
            ),
          ),
      ],
      onDidRemovePage: (page) {
        if (page.key == _accountLinkPageKey) _closeAccountLink();
        if (page.key == _publicRegistrationPageKey) _closePublicRegistration();
      },
    );
  }
}
