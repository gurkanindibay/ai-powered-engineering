import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/platform_env.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart'
    show sessionHintPreferenceKey;
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse_domain/domain/repositories/professional_repository.dart';
import 'package:sitepulse_domain/domain/repositories/public_registration_repository.dart';
import 'l10n/app_strings.dart';
import 'ui/dashboard/dashboard_controller.dart';
import 'ui/navigation/app_router.dart';
import 'ui/navigation/app_routes.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'testing/test_id.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  enableE2ESemantics();
  ensureDataRepositoriesRegistered();
  final controller = DashboardController(startAuthenticated: false);
  runApp(SitePulseApp(controller: controller, restoreSessionOnStart: true));
}

/// Attempts a silent cookie-based session restore on Flutter Web before the
/// first frame renders so browser refreshes (`F5`) keep the user signed in.
Future<bool> restoreWebSessionIfPresent(
  DashboardController controller, {
  AuthSecurityRepository? authSecurityRepository,
  ProfessionalRepository? professionalRepository,
  bool? isWebOverride,
}) async {
  if (!(isWebOverride ?? kIsWeb) || controller.isTestMode) {
    return false;
  }
  // Read before restoring, which drops the hint when the server rejects it.
  final hadSession = readPreference(sessionHintPreferenceKey) != null;
  // The E2E build restores sessions from its own stored session and runs the
  // web app and API on different ports, where the refresh cookie is never sent:
  // the probe could only answer 401 there (#1407).
  if (kE2E) {
    if (hadSession) controller.authSessionStore.sessionNotice = AppStrings.sessionEndedNotice;
    return false;
  }
  try {
    final securityRepo =
        authSecurityRepository ?? RepositoryRegistry.authSecurity();
    final restored = await securityRepo.restoreSession();
    if (restored) {
      await controller.refreshSession(repository: professionalRepository);
    }
  } catch (_) {
    // Fall through to the sign-in screen with the notice below.
  }
  if (!controller.isAuthenticated && hadSession) {
    controller.authSessionStore.sessionNotice = AppStrings.sessionEndedNotice;
  }
  return controller.isAuthenticated;
}

/// Restores a resident's cached offline dashboard on native cold start when
/// connectivity is unavailable and an authorized resident snapshot is on disk.
Future<bool> restoreNativeOfflineSessionIfPresent(
  DashboardController controller, {
  bool? isWebOverride,
}) async {
  if ((isWebOverride ?? kIsWeb) || controller.isTestMode) {
    return false;
  }
  final offline = await refreshPlatformConnectivity();
  if (!offline) return false;
  controller.setNetworkOffline(true);
  return controller.restoreOfflineResidentSession();
}

/// Turkish is the default (and today the only) locale.
const kAppLocale = Locale('tr', 'TR');

class SitePulseApp extends StatefulWidget {
  final DashboardController controller;
  final bool restoreSessionOnStart;
  final PublicRegistrationRepository? publicRegistrationRepository;
  final Uri Function()? initialBrowserUriProvider;

  const SitePulseApp({
    super.key,
    required this.controller,
    this.restoreSessionOnStart = false,
    this.publicRegistrationRepository,
    this.initialBrowserUriProvider,
  });

  @override
  State<SitePulseApp> createState() => _SitePulseAppState();
}

class _SitePulseAppState extends State<SitePulseApp> with WidgetsBindingObserver {
  late final AppRouterDelegate _routerDelegate = AppRouterDelegate(
    widget.controller,
    publicRegistrationRepository: widget.publicRegistrationRepository,
    initialBrowserUriProvider: widget.initialBrowserUriProvider,
  );
  final AppRouteParser _routeParser = const AppRouteParser();
  late bool _restoringSession =
      widget.restoreSessionOnStart &&
      !widget.controller.isAuthenticated &&
      !widget.controller.isTestMode &&
      !AppRoutes.isPublicRegistrationUri(
        (widget.initialBrowserUriProvider ?? () => Uri.base)(),
      );

  @override
  void initState() {
    super.initState();
    ensureDataRepositoriesRegistered();
    Intl.defaultLocale = 'tr_TR';
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleEscape);
    if (_restoringSession) {
      unawaited(_restoreSession());
    }
  }

  Future<void> _restoreSession() async {
    if (kIsWeb) {
      await restoreWebSessionIfPresent(widget.controller, isWebOverride: true);
    } else {
      await restoreNativeOfflineSessionIfPresent(
        widget.controller,
        isWebOverride: false,
      );
    }
    if (mounted) {
      setState(() => _restoringSession = false);
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleEscape);
    WidgetsBinding.instance.removeObserver(this);
    _routerDelegate.dispose();
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    widget.controller.updatePlatformBrightness(WidgetsBinding.instance.platformDispatcher.platformBrightness);
  }

  /// Escape closes the top full-screen page, as it closed the dialogs those
  /// pages replaced (Papara-style UX). Dialogs, sheets and menus (popup routes)
  /// keep their own Escape handling, and the router's own pages (login,
  /// dashboard) are never popped. A page route's built-in dismiss action is
  /// disabled (not barrier-dismissible), so this is handled at keyboard level.
  bool _handleEscape(KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.escape) return false;
    final navigator = _routerDelegate.navigatorKey.currentState;
    if (navigator == null || !navigator.canPop()) return false;
    Route<dynamic>? top;
    navigator.popUntil((route) {
      top = route;
      return true; // inspect only: stops at the top route without popping it
    });
    final route = top;
    if (route == null || route is PopupRoute || route.settings is Page) return false;
    navigator.maybePop();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: widget.controller.themeNotifier,
      builder: (context, _, __) {
        if (_restoringSession) {
          // No Navigator while the session is restored: a MaterialApp would report its own
          // route to the browser and replace the deep link (an emailed activation or
          // password-reset link) in the address bar before the router could read it.
          return Theme(
            data: widget.controller.isDarkMode ? AppTheme.dark() : AppTheme.light(),
            child: Localizations(
              locale: kAppLocale,
              delegates: GlobalMaterialLocalizations.delegates,
              child: MediaQuery.fromView(
                view: View.of(context),
                child: const Directionality(
                  textDirection: ui.TextDirection.ltr,
                  child: Material(
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
              ),
            ),
          );
        }
        return MaterialApp.router(
          title: 'SitePulse',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: widget.controller.isDarkMode ? ThemeMode.dark : ThemeMode.light,
          locale: kAppLocale,
          supportedLocales: const [kAppLocale],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerDelegate: _routerDelegate,
          routeInformationParser: _routeParser,
        );
      },
    );
  }
}
