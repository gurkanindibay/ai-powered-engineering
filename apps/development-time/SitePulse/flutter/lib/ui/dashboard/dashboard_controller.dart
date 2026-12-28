import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import '../components/sp_effective_date_field.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';
import 'dart:async';
import 'dart:ui' show Brightness;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import '../theme/theme_store.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/unit_state.dart';
import 'package:sitepulse_domain/domain/models/person_ref.dart';
import 'package:sitepulse_domain/domain/repositories/capital_projects_repository.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';
import '../features/capital_projects/view_models/capital_projects_controller.dart';
import 'package:sitepulse/community_api.dart';
import '../features/payments/view_models/payments_controller.dart';
import '../features/auth/view_models/auth_session_store.dart';
import '../features/reconciliation/view_models/reconciliation_controller.dart';
import '../features/residents/view_models/resident_dashboard_load.dart';
import '../features/residents/view_models/residents_controller.dart';
import 'package:sitepulse/api_client.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_domain/domain/repositories/professional_repository.dart';
import 'package:sitepulse/register_data_repositories.dart';
import 'package:sitepulse_data/data/services/bank_file_parser.dart';
import 'package:sitepulse_data/data/services/person_directory_api.dart';
import 'package:sitepulse_data/data/services/payments_phase3_api.dart';
import 'package:sitepulse_data/data/services/resident_dashboard_cache.dart';
import 'package:sitepulse_data/data/mappers/site_manager_overview_mapper.dart';
import 'package:sitepulse/platform_env.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import '../../testing/test_id.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import '../../l10n/app_strings.dart';
import '../../l10n/email_refusal.dart';
import 'package:http/http.dart' as http;
import 'role_permission_scopes.dart';
import 'dashboard_session_helpers.dart';
import 'block_structure_validation.dart';
import 'outstanding_dues.dart';
import 'audited_site_name.dart';
import 'package:google_sign_in/google_sign_in.dart';
export '../features/capital_projects/view_models/capital_projects_controller.dart'
    show ResidentCapitalProjectDetails;
part 'dashboard_controller_auth.dart';
part 'dashboard_controller_residents.dart';
part 'dashboard_controller_reconciliation.dart';
part 'dashboard_controller_payments.dart';
part 'dashboard_controller_capital.dart';

bool _isCurrentOverviewRequest(int? requestGeneration, int currentGeneration) =>
    requestGeneration == null || requestGeneration == currentGeneration;

class DashboardController extends ChangeNotifier {
  static const String _googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
  static Future<void>? _googleSignInInitialization;

  /// Server's reason for the last refused homeowner deletion, if any.
  String? get lastDeleteHomeOwnerError =>
      residentsController.lastDeleteHomeOwnerError;

  /// Modular extension helper to dispatch state change notifications.
  void notify() => notifyListeners();

  /// Extracts a user-friendly, localized error message from an HTTP response,
  /// parsing the standard `{"error": {"code": "...", "message": "..."}}` envelope.
  String extractErrorMessage(http.Response response, {String? fallback}) {
    final bodyText = utf8.decode(response.bodyBytes);
    try {
      final decoded = json.decode(bodyText);
      if (decoded is Map<String, dynamic>) {
        if (decoded['error'] is Map<String, dynamic>) {
          final err = decoded['error'] as Map<String, dynamic>;
          final code = err['code']?.toString();
          final serverMsg = err['message']?.toString();
          return AppStrings.localizedErrorMessage(code, fallback: serverMsg ?? fallback);
        } else if (decoded['error'] is String) {
          return AppStrings.localizeBackendMessage(decoded['error'] as String);
        } else if (decoded['message'] != null) {
          return AppStrings.localizeBackendMessage(decoded['message'].toString());
        }
      }
    } catch (_) {
      // Not a valid JSON envelope, fallback below.
    }
    final trimmed = bodyText.trim();
    if (trimmed.isNotEmpty && !trimmed.startsWith('{') && !trimmed.startsWith('[')) {
      return AppStrings.localizeBackendMessage(trimmed);
    }
    return fallback ?? 'İşlem başarısız oldu (HTTP ${response.statusCode})';
  }

  final AuthSessionStore authSessionStore = AuthSessionStore();
  final residentDashboardLoad = ResidentDashboardLoad();
  final CapitalProjectsRepository? _capitalProjectsRepositoryOverride;
  final ReconciliationRepository? _reconciliationRepositoryOverride;
  final ResidentsRepository? _residentsRepositoryOverride;
  CapitalProjectsController? _capitalProjectsController;
  PaymentsController? _paymentsController;
  ReconciliationController? _reconciliationController;
  ResidentsController? _residentsController;
  CapitalProjectsController get capitalProjectsController =>
      _capitalProjectsController ??= CapitalProjectsController(
        repository: capitalProjectsRepository,
        isTestMode: isTestMode,
        siteIdProvider: () => _currentManagedSite?.id,
      )..addListener(notifyListeners);
  ReconciliationController get reconciliationController =>
      _reconciliationController ??= ReconciliationController(
        repository: _resolveReconciliationRepository(),
        isTestModeProvider: () => isTestMode,
        siteIdProvider: () => _currentManagedSite?.id,
        activeUnitSiteIdProvider: () =>
            _activeUnit.siteId.isEmpty ? null : _activeUnit.siteId,
        userIdProvider: () => _userSession.id,
        requestIsCurrent: (generation) =>
            _isCurrentOverviewRequest(
              generation,
              _siteManagerOverviewRequestGeneration,
            ),
      )..addListener(notifyListeners);
  PaymentsController get paymentsController => _paymentsController ??=
      PaymentsController(
        repository: _paymentRepository(),
        isTestModeProvider: () => isTestMode,
        siteIdProvider: () => _currentManagedSite?.id,
        unitIdProvider: () => _activeUnit.id.isEmpty ? null : _activeUnit.id,
        selectedMonthProvider: () =>
            _selectedDuesMonth.isNotEmpty ? _selectedDuesMonth : null,
        refreshSiteManagerOverview: ({siteId, period, includeAncillaryData = true}) =>
            fetchSiteManagerOverview(
              siteId: siteId,
              period: period,
              includeAncillaryData: includeAncillaryData,
            ),
      )..addListener(PaymentsPhase3Api.forgetCollectionRequests)
        ..addListener(notifyListeners);
  /// EPIC-08 §3.3: one guarded occupancy command.
  Future<OccupancyTransitionResult> applyOccupancyTransition(
    String unitId, {
    required OccupancyCommand command,
    int? personId,
    String? fullName,
    String? email,
    String? phone,
    int? ownerPersonId,
    PersonRef? person,
    String? notes,
    DateTime? effectiveDate,
  }) => residentsController.applyOccupancyTransition(
    unitId: unitId,
    command: command,
    personId: personId,
    fullName: fullName,
    email: email,
    phone: phone,
    ownerPersonId: ownerPersonId,
    person: person,
    notes: notes,
    effectiveDate: effectiveDate == null
        ? null
        : formatEffectiveDate(effectiveDate),
  );

  Future<UnitOccupancyState?> fetchOccupancyState(String unitId) =>
      residentsController.fetchOccupancyState(unitId);

  ResidentsController get residentsController => _residentsController ??=
      ResidentsController(
        repository: _resolveResidentsRepository(),
        isTestModeProvider: () => isTestMode,
        canReadDirectoryProvider: () => canReadSiteDirectory,
        isManagerMyFlatOwnerProvider: () =>
            _userSession.role == UserRole.siteManager &&
            _siteAdminPath == SiteAdminActivePath.myFlatOwner,
        isSiteManagerProvider: () => _userSession.role == UserRole.siteManager,
        siteIdProvider: () => _currentManagedSite?.id,
        activeUnitIdProvider: () =>
            _activeUnit.id.isEmpty ? null : _activeUnit.id,
        fallbackUnitNumberProvider: () => _activeUnit.unitNumber.isEmpty
            ? null
            : _activeUnit.unitNumber,
        fallbackSiteIdProvider: () =>
            _activeUnit.siteId.isEmpty ? null : _activeUnit.siteId,
        fallbackFlatsProvider: () => _flatsList,
        requestIsCurrent: (generation) =>
            _isCurrentOverviewRequest(
              generation,
              _siteManagerOverviewRequestGeneration,
            ),
      )..addListener(notifyListeners);

  DashboardController({
    CapitalProjectsRepository? capitalProjectsRepository,
    ReconciliationRepository? reconciliationRepository,
    ResidentsRepository? residentsRepository,
    bool startAuthenticated = false,
    this.isTestMode = false,
  })  : _capitalProjectsRepositoryOverride = capitalProjectsRepository,
        _reconciliationRepositoryOverride = reconciliationRepository,
        _residentsRepositoryOverride = residentsRepository {
    _isAuthenticated = startAuthenticated;
    _isOffline = isPlatformOffline();
    _offlineSubscription = platformOfflineChanges().listen(setNetworkOffline);
    _sessionSubscription = ApiClient.sessionExpired.listen((_) {
      if (kE2E) writePreference(_e2eSessionKey, null);
      ResidentDashboardCache.clear();
      _restoredFromOfflineCache = false;
      _clearSessionAndSiteData();
      _isAuthenticated = false;
      authSessionStore.sessionNotice = AppStrings.sessionEndedNotice;
      notifyListeners();
    });
    _passwordChangeSubscription = ApiClient.passwordChangeRequired.listen((_) {
      if (!_isAuthenticated || _userSession.mustChangePassword) return;
      _userSession = _userSession.copyWith(mustChangePassword: true);
      _authMessage = AppStrings.localizedErrorMessage('PASSWORD_CHANGE_REQUIRED');
      notifyListeners();
    });
    _initData();
  }

  CapitalProjectsRepository get capitalProjectsRepository {
    final override = _capitalProjectsRepositoryOverride;
    if (override != null) return override;
    ensureDataRepositoriesRegistered();
    return RepositoryRegistry.capitalProjects();
  }

  ReconciliationRepository _resolveReconciliationRepository() {
    final override = _reconciliationRepositoryOverride;
    if (override != null) return override;
    ensureDataRepositoriesRegistered();
    return RepositoryRegistry.reconciliation();
  }

  ResidentsRepository _resolveResidentsRepository() {
    final override = _residentsRepositoryOverride;
    if (override != null) return override;
    ensureDataRepositoriesRegistered();
    return RepositoryRegistry.residents();
  }

  PaymentsRepository _paymentRepository() {
    ensureDataRepositoriesRegistered();
    return RepositoryRegistry.payments();
  }

  StreamSubscription<bool>? _offlineSubscription;
  StreamSubscription<void>? _sessionSubscription;
  StreamSubscription<void>? _passwordChangeSubscription;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _googleSignInSubscription;

  @override
  void dispose() {
    _offlineSubscription?.cancel();
    _sessionSubscription?.cancel();
    _passwordChangeSubscription?.cancel();
    _googleSignInSubscription?.cancel();
    _themeStore.dispose();
    _capitalProjectsController?.dispose();
    _paymentsController?.dispose();
    _reconciliationController?.dispose();
    _residentsController?.dispose();
    authSessionStore.dispose();
    super.dispose();
  }

  Future<void> prepareGoogleSignIn() {
    if (_googleClientId.isEmpty) {
      // Called from build(): cache the failure and never notify here, or every
      // rebuild would schedule another notify and the login screen would spin.
      return _googleSignInInitialization ??=
          Future<void>.error(StateError('Google sign-in client ID is not configured.'));
    }
    return _googleSignInInitialization ??= GoogleSignIn.instance.initialize(
      clientId: _googleClientId,
    ).then((_) {
      _googleSignInSubscription ??= GoogleSignIn.instance.authenticationEvents.listen(
        (event) {
          if (kIsWeb && event is GoogleSignInAuthenticationEventSignIn) {
            unawaited(_completeGoogleSignIn(event.user));
          }
        },
        onError: (Object error) {
          _authMessage = 'Google hesabıyla giriş yapılamadı. Tekrar deneyin.';
          notify();
        },
      );
    });
  }

  /// E2E builds offer the in-repo Google fake instead of Google Identity
  /// Services, so the login screen can be exercised without the real provider.
  bool get usesFakeGoogleSignIn => kE2E && !isTestMode;

  static const String _e2eGoogleTokenKey = 'e2e.googleToken';

  bool _fakeGoogleRedirectConsumed = false;

  /// Consumes the one-shot token the fake provider stored before returning to
  /// the login screen, then clears it so a reload does not sign in again.
  Future<void> consumeFakeGoogleRedirect() async {
    if (!usesFakeGoogleSignIn || _fakeGoogleRedirectConsumed) return;
    final token = readPreference(_e2eGoogleTokenKey);
    if (token == null || token.isEmpty) return;
    _fakeGoogleRedirectConsumed = true;
    writePreference(_e2eGoogleTokenKey, null);
    await _completeGoogleIdToken(token);
  }

  Future<void> _completeGoogleSignIn(GoogleSignInAccount account) =>
      _completeGoogleIdToken(
        account.authentication.idToken,
        fallbackEmail: account.email,
        fallbackName: account.displayName,
        fallbackPhoto: account.photoUrl,
      );

  /// Exchanges a verified Google ID token for a SitePulse session. The identity
  /// provider (real or the E2E fake) has already authenticated the person.
  Future<void> _completeGoogleIdToken(
    String? idToken, {
    String? fallbackEmail,
    String? fallbackName,
    String? fallbackPhoto,
  }) async {
    if (idToken == null || idToken.isEmpty) {
      _authMessage = 'Google hesabından kimlik doğrulama bilgisi alınamadı.';
      notify();
      return;
    }
    try {
      final response = await ApiClient.post(
        ApiClient.uri('/api/v1/auth/google'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'id_token': idToken}),
      ).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        _authMessage = extractErrorMessage(response, fallback: 'Google ile giriş yapılamadı.');
        notify();
        return;
      }
      final data = json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final user = data['user'] as Map<String, dynamic>?;
      if (user == null) throw const FormatException('Missing server profile');
      final email = user['email']?.toString() ?? fallbackEmail ?? '';
      final role = UserRole.fromApi(user['role']);
      final siteId = user['site_id']?.toString() ?? '';
      final unitId = user['unit_id']?.toString() ?? '';
      final mustChangePassword = user['must_change_password'] == true;
      ApiClient.setSession(data);
      if (!mustChangePassword) {
        await _loadRoleData(role: role, email: email, siteId: siteId, unitId: unitId);
      }
      final permissions = PermissionScope.granted(
        user['permissions'] as List<dynamic>? ?? const [],
      );
      _userSession = _createSession(
        role,
        AuthProvider.google,
        customName: user['full_name']?.toString() ?? fallbackName ?? email,
        customEmail: email,
        customPhone: user['phone']?.toString() ?? '',
        avatarUrl: user['avatar_url']?.toString() ?? fallbackPhoto,
        mustChangePassword: mustChangePassword,
      ).copyWith(id: user['id']?.toString(), permissions: permissions);
      _isAuthenticated = true;
      _authMessage = 'Google hesabı ile giriş yapıldı.';
      notify();
    } catch (error) {
      ApiClient.clearSession();
      _isAuthenticated = false;
      _authMessage = 'Google ile giriş tamamlanamadı. Bağlantınızı kontrol edip tekrar deneyin.';
      notify();
    }
  }

  // Session & Auth
  bool get _isAuthenticated => authSessionStore.isAuthenticated;
  set _isAuthenticated(bool value) => authSessionStore.isAuthenticated = value;
  bool get isAuthenticated => _isAuthenticated;

  /// Signed in with a temporary password: every role must set a new password
  /// before it may see or do anything else (STORY-06-06). The router shows only
  /// the password change screen while this is true.
  bool get requiresPasswordChange => _isAuthenticated && _userSession.mustChangePassword;

  /// The site's owner/resident directory (`PERSON_READ`) is the site manager's.
  /// Other roles never request it: the server would refuse it with 403.
  bool get canReadSiteDirectory => _userSession.role == UserRole.siteManager;

  /// Household members of a unit (`UNIT_MANAGE_HOUSEHOLD` / `PERSON_MANAGE`):
  /// the owner and the site manager, not a resident or an auditor. The one
  /// source for both the household fetch and the household card.
  bool get canManageHousehold =>
      _userSession.role != UserRole.homeResident &&
      (_userSession.hasPermission('UNIT_MANAGE_HOUSEHOLD') ||
          _userSession.hasPermission('PERSON_MANAGE'));

  SiteAdminActivePath _siteAdminPath = SiteAdminActivePath.managerCockpit;
  SiteAdminActivePath get siteAdminPath => _siteAdminPath;

  UserSession get _userSession => authSessionStore.userSession;
  set _userSession(UserSession value) => authSessionStore.userSession = value;
  UserSession get userSession => _userSession;
  UserRole get userRole => _userSession.role;
  bool get isHomeResident => _userSession.role == UserRole.homeResident;

  set _authMessage(String? value) => authSessionStore.authMessage = value;
  String? get authMessage => authSessionStore.authMessage;
  String? passwordChangeError; // [authMessage] is cleared by the toast.
  String? get lastSiteRegistrationError => authSessionStore.lastSiteRegistrationError;
  set _lastSiteRegistrationError(String? value) =>
      authSessionStore.lastSiteRegistrationError = value;

  static const _e2eSessionKey = 'e2e_session';
  // Theme state lives in an isolated ThemeStore so theme changes never notify
  // DashboardController listeners and domain updates never rebuild MaterialApp.
  static const themePreferenceKey = ThemeStore.themePreferenceKey;
  final ThemeStore _themeStore = ThemeStore();
  ValueListenable<ThemeMode> get themeNotifier => _themeStore;
  ThemeMode get themeMode => _themeStore.value;
  bool get isDarkMode => _themeStore.isDarkMode;

  /// Called by the app shell when the OS switches between light and dark.
  void updatePlatformBrightness(Brightness brightness) =>
      _themeStore.updatePlatformBrightness(brightness);

  void setThemeMode(ThemeMode mode) => _themeStore.setThemeMode(mode);

  // Offline Sync State
  bool _isOffline = false;
  bool _restoredFromOfflineCache = false;
  bool get isOffline => _isOffline;
  String _lastSyncTime = 'Az önce';
  String get lastSyncTime => _lastSyncTime;

  // Home Owner state
  ApartmentUnit _activeUnit = ApartmentUnit.empty;
  /// Flag indicating whether the controller is operating under active test fixtures (for unit/widget testing)
  bool isTestMode = false;


  ApartmentUnit _managerUnit = ApartmentUnit.empty;
  ApartmentUnit get activeUnit =>
      (_userSession.role == UserRole.siteManager && _siteAdminPath == SiteAdminActivePath.myFlatOwner)
          ? _managerUnit
          : _activeUnit;
  String get siteName => activeUnit.siteName.isNotEmpty
      ? activeUnit.siteName
      : (_currentManagedSite?.name ?? (_saasSites.isNotEmpty ? _saasSites.first.name : ''));

  List<DuesLiability> _duesList = [];
  List<DuesLiability> _managerDuesList = [];
  List<CapitalDuesSummary> _capitalDues = [];
  List<CapitalDuesSummary> get capitalDues => List.unmodifiable(_capitalDues);
  List<MyUnit> get myUnits => residentDashboardLoad.myUnits;

  /// Shows another of the resident's flats on every resident screen (#1711).
  Future<void> switchUnit(MyUnit unit) async {
    if (unit.unitId == _activeUnit.id) return;
    _activeUnit = _activeUnit.viewing(unit);
    // Never show the previous flat's figures under the new one.
    _duesList = [];
    _capitalDues = [];
    _accountTransactions = [];
    notifyListeners();
    await fetchResidentDashboard(unit.unitId);
  }
  List<CapitalProjectItem> get residentCapitalProjects =>
      capitalProjectsController.residentCapitalProjects;
  List<DuesLiability> get duesList {
    if (_userSession.role == UserRole.siteManager && _siteAdminPath == SiteAdminActivePath.myFlatOwner) {
      return _managerDuesList;
    }
    return _duesList;
  }
  /// Every open month together, which the home card and payment act on (#1668).
  DuesLiability get primaryDues => outstandingDues(duesList) ?? noDues(activeUnit.id);

  List<AccountTransactionItem> _accountTransactions = [];
  List<AccountTransactionItem> get accountTransactions => _accountTransactions;

  List<UnitResidentMember> get unitResidents {
    if (_userSession.role == UserRole.siteManager && _siteAdminPath == SiteAdminActivePath.myFlatOwner) {
      return residentsController.managerResidents;
    }
    return residentsController.unitResidents;
  }

  UnitInviteInfo? get unitInviteInfo => residentsController.unitInviteInfo;

  static const String _emptyAnnouncementTitle = 'Henüz site duyurusu yok';
  static const String _emptyAnnouncementContent =
      'Yönetim bir duyuru paylaştığında burada görüntülenecek.';
  String _announcementTitle = _emptyAnnouncementTitle;
  String _announcementContent = _emptyAnnouncementContent;
  String get announcementTitle => _announcementTitle;
  String get announcementContent => _announcementContent;

  /// Real site announcements (newest first) loaded from the server.
  List<SiteAnnouncement> _announcements = const [];
  List<SiteAnnouncement> get announcements => _announcements;
  int _announcementCount = 0;
  int get announcementCount => _announcementCount;

  // Manager state
  ComplexCollectionSummary _collectionSummary = ComplexCollectionSummary();
  ComplexCollectionSummary get collectionSummary => _collectionSummary;

  List<FlatPaymentStatus> _flatsList = [];
  List<FlatPaymentStatus> get flatsList => filterFlats(_flatsList, _flatFilter);

  String _flatFilter = 'ALL';
  String get flatFilter => _flatFilter;

  // Monthly Dues State
  String _selectedDuesMonth = '';
  String get selectedDuesMonth => _selectedDuesMonth;

  List<String> get availableDuesMonths => _availableDuesMonths;
  List<String> _availableDuesMonths = [];

  List<DuesPeriodItem> get duesPeriods => _duesPeriods ?? const [];
  List<DuesPeriodItem>? _duesPeriods; // Null until loaded; test mode has no backend.
  bool get duesPeriodsKnown => _duesPeriods != null || isTestMode;
  bool get canAccrueSelectedDuesPeriod =>
      findDuesPeriod(duesPeriods, _selectedDuesMonth)?.canAccrue ?? true;

  Future<void> fetchDuesPeriods() async {
    final siteId = _currentManagedSite?.id;
    if (siteId == null || siteId.isEmpty || isTestMode) return;
    try {
      final response = await ApiClient.get(ApiClient.uri(
        '/api/v1/dues/periods',
        {'site_id': siteId},
      )).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) {
        AppLogger.warn(
          'Period list request failed',
          tag: 'DuesPeriods',
          context: {'status_code': response.statusCode},
        );
        return;
      }
      final rows = json.decode(utf8.decode(response.bodyBytes)) as List<dynamic>;
      _duesPeriods = rows
          .whereType<Map<String, dynamic>>()
          .map(DuesPeriodItem.fromJson)
          .toList();
      notifyListeners();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Period list request failed before receiving a response',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Close-dialog figures; `null` when they cannot be loaded.
  Future<DuesPeriodSummary?> fetchDuesPeriodSummary(String periodId) =>
      PaymentsPhase3Api.billingPeriodSummaryOrNull(periodId);

  Future<DuesPeriodCollection?> fetchDuesPeriodCollection(String periodId) =>
      PaymentsPhase3Api.billingPeriodCollectionOrNull(periodId);

  // period-refusal: shown by dues_reopen_refusal.dart
  Future<RefusableResult> requestDuesPeriodReopen(
    String periodId,
    String reason,
  ) async {
    try {
      await PaymentsPhase3Api.requestBillingPeriodReopen(periodId, reason);
      await fetchDuesPeriods();
      return (ok: true, refusal: null);
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Billing period reopen request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      return (
        ok: false,
        refusal: PeriodRefusalCatalogue.parseCode(error.toString()),
      );
    }
  }

  final Map<String, List<FlatPaymentStatus>> _monthlyFlats = {};

  void setSelectedDuesMonth(String month) {
    if (_selectedDuesMonth != month) {
      _selectedDuesMonth = month;
      if (_monthlyFlats.containsKey(month) && _monthlyFlats[month]!.isNotEmpty) {
        _flatsList = List<FlatPaymentStatus>.from(_monthlyFlats[month]!);
        _syncCollectionSummaryForMonth(month);
      }
      fetchSiteManagerOverview(siteId: _currentManagedSite?.id, period: month);
      notifyListeners();
    }
  }

  void _syncCollectionSummaryForMonth(String month) {
    _collectionSummary = summarizeFlats(_monthlyFlats[month] ?? _flatsList);
  }

  /// Every unit of the selected month, whatever the status filter is.
  List<FlatPaymentStatus> get monthFlats =>
      _monthlyFlats[_selectedDuesMonth] ?? _flatsList;

  List<FlatPaymentStatus> get currentMonthFlats =>
      filterFlats(monthFlats, _flatFilter);

  ComplexCollectionSummary get currentMonthSummary =>
      summarizeFlats(monthFlats);

  List<ReconciliationQueueItem> get unmatchedBankTransactions =>
      _reconciliationQueue.where((item) => item.isUnmatched).toList();

  int get unmatchedBankCount => unmatchedBankTransactions.length;

  List<RegistrationRequestItem> get _pendingRegistrations =>
      residentsController.pendingRegistrations;
  set _pendingRegistrations(List<RegistrationRequestItem> value) =>
      residentsController.pendingRegistrations = value;
  List<RegistrationRequestItem> get pendingRegistrations =>
      residentsController.pendingRegistrations;

  ApprovalSuccessInfo? _approvalSuccessInfo;
  ApprovalSuccessInfo? get approvalSuccessInfo => _approvalSuccessInfo;

  ProvisionedHomeOwnerCredentials? get _provisionedHomeOwner =>
      authSessionStore.provisionedHomeOwner;
  set _provisionedHomeOwner(ProvisionedHomeOwnerCredentials? value) =>
      authSessionStore.provisionedHomeOwner = value;
  ProvisionedHomeOwnerCredentials? get provisionedHomeOwner =>
      authSessionStore.provisionedHomeOwner;

  bool _isRegisteringHomeOwner = false;
  /// True while a home owner registration is waiting for the server.
  bool get isRegisteringHomeOwner => _isRegisteringHomeOwner;
  String? _lastHomeOwnerError;
  /// The last registration failure, for the form to show next to its submit button.
  String? get lastHomeOwnerError => _lastHomeOwnerError;
  bool _siteAdminResetNeedsStepUp = false;
  /// The last site manager password reset was refused until the user re-enters their password.
  bool get siteAdminResetNeedsStepUp => _siteAdminResetNeedsStepUp;
  bool _homeOwnerUpdateNeedsStepUp = false;
  /// The last edit changed a login email and the server asked for a password check first.
  bool get homeOwnerUpdateNeedsStepUp => _homeOwnerUpdateNeedsStepUp;
  List<String> _pendingEmailChanges = const [];
  /// Login emails from the last edit that wait for confirmation from the new address.
  List<String> get pendingEmailChanges => _pendingEmailChanges;

  List<HomeOwnerItem> get _homeOwners => residentsController.homeOwners;
  set _homeOwners(List<HomeOwnerItem> value) => residentsController.homeOwners = value;
  List<HomeOwnerItem> get homeOwners => residentsController.homeOwners;

  Map<String, List<OccupancyHistoryItem>> get _localOccupancyHistory => residentsController.localOccupancyHistory;
  Map<String, List<OccupancyHistoryItem>> get localOccupancyHistory => residentsController.localOccupancyHistory;

  bool get isLoadingHomeOwners => residentsController.isLoadingHomeOwners;
  Object? get homeOwnersError => residentsController.homeOwnersError;

  // SaaS Admin & Managed Site state
  List<TenantSiteItem> _saasSites = [];
  List<TenantSiteItem> get saasSites => _saasSites;

  SaasGlobalStats? _saasStats;

  /// Live platform metrics from `/api/v1/saas/stats`; null until first load.
  SaasGlobalStats? get saasStats => _saasStats;

  List<DevQuickUser> _devUsers = [];
  List<DevQuickUser> get devUsers => _devUsers;
  bool _devUsersLoaded = false;
  bool get devUsersLoaded => _devUsersLoaded;

  TenantSiteItem? _currentManagedSite;
  TenantSiteItem? get currentManagedSite => _currentManagedSite;

  List<TenantSiteItem> _managedSitesList = [];
  List<TenantSiteItem> get managedSitesList => _managedSitesList;

  ProvisionedSiteCredentials? get _provisionedCredentials =>
      authSessionStore.provisionedCredentials;
  set _provisionedCredentials(ProvisionedSiteCredentials? value) =>
      authSessionStore.provisionedCredentials = value;
  ProvisionedSiteCredentials? get provisionedCredentials =>
      authSessionStore.provisionedCredentials;

  // Bank Statement Ingestion & Automated Reconciliation State (STORY-07-02)
  List<ReconciliationQueueItem> _reconciliationQueue = [];
  List<ReconciliationQueueItem> get reconciliationQueue => _reconciliationQueue;

  final Set<String> _processedTransactionIds = {};

  String? _reconciliationSuccessMessage;
  String? get reconciliationSuccessMessage => _reconciliationSuccessMessage;

  final List<ReconciliationHostMessage> _sentHostMessages = [];
  List<ReconciliationHostMessage> get sentHostMessages => List.unmodifiable(_sentHostMessages);

  // Site Bank Account Configuration State (STORY-08-01)
  SiteBankAccount? get _siteBankAccount => reconciliationController.siteBankAccount;
  set _siteBankAccount(SiteBankAccount? value) =>
      reconciliationController.siteBankAccount = value;
  SiteBankAccount? get siteBankAccount => reconciliationController.siteBankAccount;

  List<BankCatalogEntry> get bankCatalog => reconciliationController.bankCatalog;

  // House Types & Dues Tariffs
  List<HouseTypeTariff> _houseTypes = [];
  List<HouseTypeTariff> get houseTypes {
    final seen = <String>{};
    final unique = <HouseTypeTariff>[];
    for (final ht in _houseTypes) {
      if (seen.add(ht.typeName.toLowerCase())) {
        unique.add(ht);
      }
    }
    return unique;
  }

  @visibleForTesting
  void setHouseTypesForTesting(List<HouseTypeTariff> types) {
    _houseTypes = List.from(types);
    notifyListeners();
  }

  Future<void> fetchHouseTypes({String? siteId, int? requestGeneration}) async {
    await refreshHouseTypes(siteId: siteId, requestGeneration: requestGeneration);
  }

  /// Loads the site's house types and reports whether the server answered, so a
  /// caller that must not guess a tariff can refuse instead.
  Future<bool> refreshHouseTypes({String? siteId, int? requestGeneration}) async {
    if (isTestMode) return true;
    final effectiveSiteId = siteId ?? _currentManagedSite?.id ?? '1';
    try {
      final url = Uri.parse('${ApiClient.baseUrl}/api/v1/site-admin/house-types?site_id=$effectiveSiteId');
      final response = await ApiClient.get(url).timeout(const Duration(seconds: 6));
      if (response.statusCode == 200 && _isCurrentOverviewRequest(requestGeneration, _siteManagerOverviewRequestGeneration)) {
        final list = json.decode(utf8.decode(response.bodyBytes)) as List<dynamic>;
        _houseTypes = list.map((item) => HouseTypeTariff.fromJson(item as Map<String, dynamic>)).toList();
        notifyListeners();
        return true;
      }
    } catch (e) {
      debugPrint('fetchHouseTypes error: $e');
    }
    return false;
  }

  Future<String?> saveHouseType({
    String? id,
    required String typeName,
    required Decimal duesAmount,
    String? description,
    String? siteId,
  }) async {
    final trimmedName = typeName.trim();
    final effectiveSiteId = siteId ?? _currentManagedSite?.id ?? '1';
    if (!isTestMode) {
      try {
        final path = id == null
            ? '/api/v1/site-admin/house-types?site_id=$effectiveSiteId'
            : '/api/v1/site-admin/house-types/$id?site_id=$effectiveSiteId';
        final url = Uri.parse('${ApiClient.baseUrl}$path');
        final headers = {'Content-Type': 'application/json'};
        final payload = json.encode({
          'type_name': trimmedName,
          'dues_amount': duesAmount.toString(),
          'description': description,
        });
        final response = await (id == null
                ? ApiClient.post(url, headers: headers, body: payload)
                : ApiClient.put(url, headers: headers, body: payload))
            .timeout(const Duration(seconds: 4));
        if (response.statusCode == 200 || response.statusCode == 201) {
          await fetchHouseTypes(siteId: effectiveSiteId);
          return null;
        }
        return extractErrorMessage(
          response,
          fallback: 'Konut tipi kaydedilemedi. Lütfen tekrar deneyiniz.',
        );
      } catch (e) {
        AppLogger.warn('saveHouseType error: $e', tag: 'Residents');
        return 'Sunucuya ulaşılamadı. Lütfen tekrar deneyiniz.';
      }
    }
    final duplicate = _houseTypes
        .where((h) => (id == null || h.id != id) && h.typeName.trim().toLowerCase() == trimmedName.toLowerCase())
        .firstOrNull;
    if (duplicate != null) {
      return "'${duplicate.typeName}' konut tipi zaten ${formatTry(duplicate.duesAmount)} tutarıyla tanımlı.";
    }
    final existingIdx = id != null ? _houseTypes.indexWhere((h) => h.id == id) : -1;
    if (id != null && existingIdx == -1) return 'Konut tipi bulunamadı.';
    final nextId = existingIdx != -1
        ? _houseTypes[existingIdx].id
        : '${_houseTypes.fold<int>(0, (m, h) => (int.tryParse(h.id) ?? 0) > m ? int.parse(h.id) : m) + 1}';
    final newHt = HouseTypeTariff(
      id: nextId,
      siteId: effectiveSiteId,
      typeName: trimmedName,
      duesAmount: duesAmount,
      description: description,
    );
    if (existingIdx != -1) {
      _houseTypes[existingIdx] = newHt;
    } else {
      _houseTypes.add(newHt);
    }
    notifyListeners();
    return null;
  }

  Future<bool> deleteHouseType(String id, {String? siteId}) async {
    final effectiveSiteId = siteId ?? _currentManagedSite?.id ?? '1';
    if (!isTestMode) {
      try {
        final url = Uri.parse('${ApiClient.baseUrl}/api/v1/site-admin/house-types/$id?site_id=$effectiveSiteId');
        await ApiClient.delete(url).timeout(const Duration(seconds: 4));
      } catch (e) {
        debugPrint('deleteHouseType error: $e');
      }
    }
    _houseTypes.removeWhere((h) => h.id == id);
    notifyListeners();
    return true;
  }

  // Site Blocks
  List<String> _blocks = [];
  List<String> get blocks {
    final seen = <String>{};
    final unique = <String>[];
    for (final b in _blocks) {
      final trimmed = b.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed.toLowerCase())) {
        unique.add(trimmed);
      }
    }
    return unique.isNotEmpty ? unique : const ['A Blok', 'B Blok'];
  }

  @visibleForTesting
  void setBlocksForTesting(List<String> b) {
    final seen = <String>{};
    final unique = <String>[];
    for (final item in b) {
      final trimmed = item.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed.toLowerCase())) {
        unique.add(trimmed);
      }
    }
    _blocks = unique;
    notifyListeners();
  }

  Future<void> fetchBlocks({String? siteId, int? requestGeneration}) async {
    final effectiveSiteId = siteId ?? _currentManagedSite?.id ?? '1';
    if (!isTestMode) {
      try {
        final url = Uri.parse('${ApiClient.baseUrl}/api/v1/site-admin/blocks?site_id=$effectiveSiteId');
        final response = await ApiClient.get(url).timeout(const Duration(seconds: 4));
        if (response.statusCode == 200 && _isCurrentOverviewRequest(requestGeneration, _siteManagerOverviewRequestGeneration)) {
          final list = json.decode(utf8.decode(response.bodyBytes)) as List<dynamic>;
          final seen = <String>{};
          final parsed = <String>[];
          for (final item in list) {
            final name = (item as Map<String, dynamic>)['block_name']?.toString().trim() ?? '';
            if (name.isNotEmpty && seen.add(name.toLowerCase())) {
              parsed.add(name);
            }
          }
          if (parsed.isNotEmpty) {
            _blocks = parsed;
            notifyListeners();
            return;
          }
        }
      } catch (e) {
        debugPrint('fetchBlocks error: $e');
      }
    }
    if (_blocks.isEmpty && _isCurrentOverviewRequest(requestGeneration, _siteManagerOverviewRequestGeneration)) {
      _blocks = ['A Blok', 'B Blok'];
      notifyListeners();
    }
  }

  Future<bool> saveBlock({
    required String blockName,
    int? totalFloors,
    String? siteId,
  }) async {
    final effectiveSiteId = siteId ?? _currentManagedSite?.id ?? '1';
    final trimmed = blockName.trim();
    if (trimmed.isEmpty) return false;

    if (!isTestMode) {
      try {
        final url = Uri.parse('${ApiClient.baseUrl}/api/v1/site-admin/blocks?site_id=$effectiveSiteId');
        final response = await ApiClient.post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: json.encode({
            'block_name': trimmed,
            'total_floors': totalFloors ?? 10,
          }),
        ).timeout(const Duration(seconds: 4));
        if (response.statusCode == 200 || response.statusCode == 201) {
          await fetchBlocks(siteId: effectiveSiteId);
          return true;
        }
      } catch (e) {
        debugPrint('saveBlock error: $e');
      }
    }
    final existingIdx = _blocks.indexWhere((b) => b.toLowerCase() == trimmed.toLowerCase());
    if (existingIdx == -1) {
      _blocks.add(trimmed);
      notifyListeners();
    }
    return true;
  }

  /// Creates a block together with its units in one manager action (#285).
  ///
  /// Runs the two commands the backend exposes for site structure:
  /// `POST /api/v1/site-admin/blocks` and `POST /api/v1/site-admin/units`, then
  /// reloads the blocks and the unit directory so every screen shows the new
  /// units. When [monthlyDues] is given the tariff is checked against the
  /// site's existing types first: an existing type is reused only at the same
  /// amount, and a new type is created through
  /// `POST /api/v1/site-admin/house-types` (a unit can only point at a
  /// registered house type). This form never reprices another block's units.
  ///
  /// Returns `null` on success, or a Turkish message for the form to show. A
  /// refused or unreachable call never pretends the structure was created.
  Future<String?> createBlockWithUnits({
    required String blockName,
    required int startUnit,
    required int unitCount,
    int totalFloors = 10,
    String? houseType,
    Decimal? monthlyDues,
    String? siteId,
  }) async {
    final trimmedName = blockName.trim();
    final trimmedHouseType = houseType?.trim() ?? '';
    final validationError = validateBlockStructure(
      blockName: trimmedName,
      startUnit: startUnit,
      unitCount: unitCount,
      totalFloors: totalFloors,
      houseType: trimmedHouseType,
      monthlyDues: monthlyDues,
    );
    if (validationError != null) return validationError;

    final effectiveSiteId = siteId ??
        _currentManagedSite?.id ??
        (_activeUnit.siteId.isNotEmpty ? _activeUnit.siteId : '');
    if (effectiveSiteId.isEmpty) {
      return 'Yönetilen site bilgisi yüklenemedi. Sayfayı yenileyip tekrar deneyin.';
    }

    // A house type and its tariff are site-wide, so an existing type is reused
    // and never repriced from this form: the manager changes a tariff in
    // "Konut Tipleri & Tarifeler", which is the screen built for that.
    HouseTypeTariff? existingTariff;
    if (monthlyDues != null) {
      if (!isTestMode && !await refreshHouseTypes(siteId: effectiveSiteId)) {
        return 'Konut tipleri yüklenemedi; aidat tarifesi doğrulanmadığı için kayıt yapılmadı. Lütfen tekrar deneyin.';
      }
      final wantedName = trimmedHouseType.toLowerCase();
      for (final type in _houseTypes) {
        if (type.typeName.toLowerCase() == wantedName) {
          existingTariff = type;
          break;
        }
      }
      if (existingTariff != null && existingTariff.duesAmount != monthlyDues) {
        return "'${existingTariff.typeName}' konut tipi zaten ${formatTry(existingTariff.duesAmount)} aidatla tanımlı. "
            'Aynı konut tipine farklı aidat kaydedilemez; Konut Tipleri & Tarifeler ekranından güncelleyin '
            'veya yeni bir konut tipi adı girin.';
      }
    }
    final createsTariff = monthlyDues != null && existingTariff == null;
    // Reused types are sent by their registered spelling, so a manager typing
    // "flat" stores the same "Flat" the unit's house_type_id points at.
    final resolvedHouseType = existingTariff?.typeName ??
        (trimmedHouseType.isEmpty ? null : trimmedHouseType);

    if (isTestMode) {
      _addBlockWithUnitsLocally(
        siteId: effectiveSiteId,
        blockName: trimmedName,
        startUnit: startUnit,
        unitCount: unitCount,
        houseType: resolvedHouseType,
        monthlyDues: monthlyDues,
        createTariff: createsTariff,
      );
      notify();
      return null;
    }

    final headers = {'Content-Type': 'application/json'};
    try {
      final blockResponse = await ApiClient.post(
        Uri.parse('${ApiClient.baseUrl}/api/v1/site-admin/blocks?site_id=$effectiveSiteId'),
        headers: headers,
        body: json.encode({
          'block_name': trimmedName,
          'total_floors': totalFloors,
        }),
      ).timeout(const Duration(seconds: 10));
      ApiClient.decode(blockResponse);

      if (createsTariff) {
        final tariffResponse = await ApiClient.post(
          Uri.parse('${ApiClient.baseUrl}/api/v1/site-admin/house-types?site_id=$effectiveSiteId'),
          headers: headers,
          body: json.encode({
            'type_name': trimmedHouseType,
            'dues_amount': monthlyDues.toString(),
            'description': 'Blok oluşturulurken tanımlandı',
          }),
        ).timeout(const Duration(seconds: 10));
        ApiClient.decode(tariffResponse);
      }

      final unitsResponse = await ApiClient.post(
        Uri.parse('${ApiClient.baseUrl}/api/v1/site-admin/units?site_id=$effectiveSiteId'),
        headers: headers,
        body: json.encode({
          'block_name': trimmedName,
          'start_unit': startUnit,
          'end_unit': startUnit + unitCount - 1,
          if (resolvedHouseType != null) 'house_type': resolvedHouseType,
        }),
      ).timeout(const Duration(seconds: 15));
      ApiClient.decode(unitsResponse);
    } on ApiException catch (e) {
      AppLogger.warn(
        'Block or unit create was refused',
        tag: 'Residents',
        context: {'status_code': e.statusCode, 'code': e.code},
      );
      // A failed unit call after a successful block call leaves the block in
      // place; reload it so the directory reflects what really exists.
      await _reloadStructure(effectiveSiteId, refreshTariffs: createsTariff);
      return e.statusCode >= 500
          ? 'Blok veya daireler oluşturulamadı. Lütfen tekrar deneyin. (Referans: ${e.traceId ?? '-'})'
          : AppStrings.localizedErrorMessage(e.code, fallback: e.message);
    } catch (e) {
      AppLogger.warn('Block or unit create did not reach the server: $e', tag: 'Residents');
      await _reloadStructure(effectiveSiteId, refreshTariffs: createsTariff);
      return 'Sunucuya ulaşılamadı. Blok veya daireler oluşturulmadı; bağlantınızı kontrol edip tekrar deneyin.';
    }

    await _reloadStructure(effectiveSiteId, refreshTariffs: createsTariff);
    return null;
  }

  Future<void> _reloadStructure(String siteId, {required bool refreshTariffs}) async {
    await fetchBlocks(siteId: siteId);
    if (refreshTariffs) {
      await fetchHouseTypes(siteId: siteId);
    }
    await fetchHomeOwners(siteId: siteId);
    await fetchSiteManagerOverview(
      siteId: siteId,
      period: _selectedDuesMonth,
      includeAncillaryData: false,
    );
  }

  /// Offline simulation of the structure commands for widget tests.
  void _addBlockWithUnitsLocally({
    required String siteId,
    required String blockName,
    required int startUnit,
    required int unitCount,
    required String? houseType,
    required Decimal? monthlyDues,
    required bool createTariff,
  }) {
    final existingBlockIdx = _blocks.indexWhere((b) => b.toLowerCase() == blockName.toLowerCase());
    if (existingBlockIdx == -1) {
      _blocks.add(blockName);
    }
    if (createTariff && monthlyDues != null && houseType != null) {
      _houseTypes.add(HouseTypeTariff(
        id: '${_houseTypes.length + 1}',
        siteId: siteId,
        typeName: houseType,
        duesAmount: monthlyDues,
        description: 'Blok oluşturulurken tanımlandı',
      ));
    }
    final existingKeys = {
      for (final unit in _homeOwners) '${unit.block.toLowerCase().trim()}-${unit.unitNo}',
    };
    for (var offset = 0; offset < unitCount; offset++) {
      final unitNo = startUnit + offset;
      if (!existingKeys.add('${blockName.toLowerCase()}-$unitNo')) {
        continue;
      }
      _homeOwners.add(HomeOwnerItem(
        unitId: 'local-${blockName.toLowerCase()}-$unitNo',
        siteId: siteId,
        block: blockName,
        unitNo: unitNo,
        floor: ((unitNo - 1) ~/ 4) + 1,
        ownerFullName: '',
        email: '',
        phone: '',
        landShare: '1',
        monthlyDues: monthlyDues ?? Decimal.zero,
        houseType: houseType,
        isResident: false,
        mustChangePassword: false,
        createdAt: DateTime.now(),
        occupancyStatus: 'VACANT',
      ));
    }
  }

  String? get bankStatementError => reconciliationController.bankStatementError;
  void clearBankStatementError() {
    reconciliationController.bankStatementError = null;
    notifyListeners();
  }
  void setBankStatementError(String error) {
    reconciliationController.bankStatementError = error;
    notifyListeners();
  }

  void _initData() {
    _userSession = _createSession(UserRole.homeOwner, AuthProvider.local);
    _activeUnit = ApartmentUnit.empty;
    _siteBankAccount = null;
    _duesList = [];
    _managerDuesList = [];
    _flatsList = [];
    _pendingRegistrations = [];
    _saasSites = [];
    _saasStats = null;
    _saasSitesLoad = null;
    _managedSitesList = [];
    _currentManagedSite = null;
    residentsController.unitResidents = [];
    _monthlyFlats.clear();
    _reconciliationQueue = [];
    _accountTransactions = [];
    _collectionSummary = ComplexCollectionSummary.zero();
    paymentsController.clear();

    if (isTestMode) {
      _houseTypes = [
        HouseTypeTariff(id: '1', siteId: '1', typeName: '1+1', duesAmount: Decimal.parse('1000.00'), description: '1 Oda 1 Salon'),
        HouseTypeTariff(id: '2', siteId: '1', typeName: '2+1', duesAmount: Decimal.parse('1400.00'), description: '2 Oda 1 Salon'),
        HouseTypeTariff(id: '3', siteId: '1', typeName: '3+1', duesAmount: Decimal.parse('1800.00'), description: '3 Oda 1 Salon'),
        HouseTypeTariff(id: '4', siteId: '1', typeName: '4+1', duesAmount: Decimal.parse('2200.00'), description: '4 Oda 1 Salon'),
        HouseTypeTariff(id: '5', siteId: '1', typeName: 'Dublex', duesAmount: Decimal.parse('2500.00'), description: 'Çatı Dubleks / Bahçe Katı'),
      ];
      _blocks = ['A Blok', 'B Blok'];
    }

    if (_activeUnit.id.isNotEmpty) {
      fetchResidentDashboard();
    }
    if (_currentManagedSite?.id.isNotEmpty == true) {
      fetchReconciliationQueue();
    }
    if (!isTestMode) {
      // Sites and stats need a session, so they load after sign-in (#1407).
      _restoreE2ESession();
    }
  }

  void _restoreE2ESession() {
    if (!kE2E || isTestMode) return;
    final raw = readPreference(_e2eSessionKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final data = json.decode(raw) as Map<String, dynamic>;
      final userData = data['user'] as Map<String, dynamic>?;
      if (userData == null || userData.isEmpty) return;
      final email = userData['email']?.toString().trim() ?? '';
      final role = UserRole.fromApi(userData['role']?.toString() ?? '');
      final siteId = userData['site_id']?.toString() ?? '';
      final unitId = userData['unit_id']?.toString() ?? '';
      final rawName = userData['full_name']?.toString().trim() ?? '';
      final fullName = rawName.isNotEmpty ? rawName : email;
      final phone = userData['phone']?.toString() ?? '';
      final mustChangePassword = userData['must_change_password'] == true;
      final permissions = PermissionScope.granted(
        userData['permissions'] as List<dynamic>? ?? const [],
      );
      ApiClient.setSession(data);
      _userSession = _createSession(
        role,
        AuthProvider.local,
        customName: fullName,
        customEmail: email,
        customPhone: phone,
        mustChangePassword: mustChangePassword,
      ).copyWith(id: userData['id']?.toString(), permissions: permissions);
      _isAuthenticated = true;
      if (!mustChangePassword) {
        unawaited(
          _loadRoleData(role: role, email: email, siteId: siteId, unitId: unitId)
              .then((_) => notify()),
        );
      }
    } catch (_) {
      writePreference(_e2eSessionKey, null);
    }
  }

  @visibleForTesting
  void setDuesForTesting(List<DuesLiability> dues) {
    _duesList = List.from(dues);
    notifyListeners();
  }

  @visibleForTesting
  void setFlatsForTesting(List<FlatPaymentStatus> flats) {
    _flatsList = List.from(flats);
    _monthlyFlats['Eylül 2026'] = List.from(flats);
    _monthlyFlats['Ağustos 2026'] = flats.map((f) {
      if (f.unitNo == 14 || f.unitNo == 15) {
        return f.copyWith(amountDue: f.billedAmount, collectedAmount: Decimal.zero, isPaid: false, daysOverdue: 35);
      }
      return f.copyWith(amountDue: Decimal.zero, collectedAmount: f.billedAmount, isPaid: true, daysOverdue: 0, paidDateStr: '12 Ağu');
    }).toList();
    _monthlyFlats['Temmuz 2026'] = flats.map((f) {
      if (f.unitNo == 14) {
        return f.copyWith(amountDue: f.billedAmount, collectedAmount: Decimal.zero, isPaid: false, daysOverdue: 65);
      }
      return f.copyWith(amountDue: Decimal.zero, collectedAmount: f.billedAmount, isPaid: true, daysOverdue: 0, paidDateStr: '10 Tem');
    }).toList();
    _monthlyFlats['Ekim 2026'] = flats.map((f) {
      if (f.unitNo == 1 || f.unitNo == 7) {
        return f.copyWith(amountDue: Decimal.zero, collectedAmount: f.billedAmount, isPaid: true, daysOverdue: 0, paidDateStr: '01 Eki');
      }
      return f.copyWith(amountDue: f.billedAmount, collectedAmount: Decimal.zero, isPaid: false, daysOverdue: 0);
    }).toList();
    notifyListeners();
  }

  @visibleForTesting
  void setSelectedDuesMonthForTesting(String month) {
    _selectedDuesMonth = month;
  }

  @visibleForTesting
  void setPendingRegistrationsForTesting(List<RegistrationRequestItem> items) {
    _pendingRegistrations = List.from(items);
    notifyListeners();
  }

  @visibleForTesting
  void setSaasStatsForTesting(SaasGlobalStats? stats) {
    _saasStats = stats;
    notifyListeners();
  }

  @visibleForTesting
  void setSaasSitesForTesting(List<TenantSiteItem> sites) {
    _saasSites = List.from(sites);
    if (sites.isNotEmpty) {
      _managedSitesList = List.from(sites);
      _currentManagedSite = sites.first;
    }
    notifyListeners();
  }

  @visibleForTesting
  void setManagedSitesForTesting(TenantSiteItem current, List<TenantSiteItem> sites) {
    _currentManagedSite = current;
    _managedSitesList = List.from(sites);
    notifyListeners();
  }

  @visibleForTesting
  void setReconciliationQueueForTesting(List<ReconciliationQueueItem> items) {
    _reconciliationQueue = List.from(items);
    notifyListeners();
  }

  @visibleForTesting
  void setAccountTransactionsForTesting(List<AccountTransactionItem> items) {
    _accountTransactions = List.from(items);
    notifyListeners();
  }

  @visibleForTesting
  void setActiveUnitForTesting(ApartmentUnit unit) {
    _activeUnit = unit;
    notifyListeners();
  }

  @visibleForTesting
  void setMatchingCriteriaForTesting(UnitMatchingCriteria criteria) {
    paymentsController.matchingCriteria = criteria;
    notifyListeners();
  }

  @visibleForTesting
  void setSiteBankAccountForTesting(SiteBankAccount account) {
    _siteBankAccount = account;
    notifyListeners();
  }

  @visibleForTesting
  void setUnitResidentsForTesting(List<UnitResidentMember> members) {
    residentsController.unitResidents = List.from(members);
    notifyListeners();
  }

  @visibleForTesting
  void setManagerUnitForTesting(ApartmentUnit unit) {
    _managerUnit = unit;
    notifyListeners();
  }

  @visibleForTesting
  void setManagerResidentsForTesting(List<UnitResidentMember> members) {
    residentsController.managerResidents = List.from(members);
    notifyListeners();
  }

  @visibleForTesting
  void setDuesPeriodsForTesting(List<DuesPeriodItem> periods) {
    _duesPeriods = List.from(periods);
    notifyListeners();
  }

  @visibleForTesting
  void setAvailableDuesMonthsForTesting(List<String> months) {
    _availableDuesMonths = List.from(months);
    notifyListeners();
  }

  @visibleForTesting
  void clearAllDataForTesting() {
    _duesList = [];
    _managerDuesList = [];
    _flatsList = [];
    _monthlyFlats.clear();
    _availableDuesMonths.clear();
    _selectedDuesMonth = '';
    _pendingRegistrations = [];
    _saasSites = [];
    _currentManagedSite = null;
    _managedSitesList = [];
    _reconciliationQueue = [];
    _accountTransactions = [];
    _activeUnit = ApartmentUnit.empty;
    _managerUnit = ApartmentUnit.empty;
    residentsController.unitResidents = [];
    residentsController.managerResidents = [];
    _collectionSummary = ComplexCollectionSummary();
    _userSession = _createSession(_userSession.role, _userSession.authProvider);
    capitalProjectsController.clear();
    notifyListeners();
  }

  @visibleForTesting
  void clearCapitalProjectsForTesting() {
    capitalProjectsController.clear();
  }

  UnitMatchingCriteria? get matchingCriteria => paymentsController.matchingCriteria;

  Future<bool> resetAllDemoData() async {
    if (!isTestMode) {
      try {
        final url = ApiClient.uri('/api/v1/system/reset-demo-data');
        await ApiClient.post(url).timeout(const Duration(seconds: 3));
      } catch (e) {
        debugPrint('resetAllDemoData remote error: $e');
      }
    }

    _activeUnit = _activeUnit.copyWith(
      advancePayment: Decimal.zero,
    );
    _duesList = [];
    _managerDuesList = [];
    _reconciliationQueue.clear();
    _processedTransactionIds.clear();
    _accountTransactions = [];
    _sentHostMessages.clear();
    _reconciliationSuccessMessage = null;
    _pendingRegistrations.clear();

    _zeroFlatLedger();

    if (_activeUnit.id.isNotEmpty && !isTestMode) {
      await fetchResidentDashboard(_activeUnit.id);
      await fetchUnitMatchingCriteria(_activeUnit.id);
    }
    if (_currentManagedSite?.id.isNotEmpty == true && !isTestMode) {
      await fetchReconciliationQueue(_currentManagedSite!.id);
    }
    notifyListeners();
    return true;
  }

  Future<bool> accrueTestDue([String? unitId]) async {
    final effectiveUnitId = unitId ?? (_activeUnit.id.isNotEmpty ? _activeUnit.id : null);
    try {
      final url = ApiClient.uri('/api/v1/system/accrue-test-due');
      await ApiClient.post(url).timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('accrueTestDue remote error: $e');
    }

    if (effectiveUnitId != null && effectiveUnitId.isNotEmpty) {
      await fetchResidentDashboard(effectiveUnitId);
    }
    notifyListeners();
    return true;
  }

  Future<void> fetchResidentDashboard([String? unitId]) async {
    final requestedActiveUnitId = _activeUnit.id;
    final effectiveUnitId =
        unitId ?? (_activeUnit.id.isNotEmpty ? _activeUnit.id : null);
    if (effectiveUnitId == null || effectiveUnitId.isEmpty) return;
    fetchUnitMatchingCriteria(effectiveUnitId);
    if (isTestMode || canManageHousehold) {
      fetchHouseholdMembers(effectiveUnitId);
    }
    try {
      final url = ApiClient.uri('/api/v1/residents/$effectiveUnitId/dashboard');
      final response = await ApiClient.get(url)
          .timeout(ResidentDashboardLoad.requestTimeout);
      if (response.statusCode == 200) {
        if (_activeUnit.id != requestedActiveUnitId) return;
        final data = json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final snapshot = ResidentDashboardSnapshot.fromJson(data, effectiveUnitId);
        if (_activeUnit.id == effectiveUnitId && await _openIndebtedFlat(snapshot.myUnits)) return;
        // Set before applying: the snapshot notifies listeners.
        residentDashboardLoad.markAnswered(effectiveUnitId);
        _applySnapshot(snapshot, updateUnit: _activeUnit.id == effectiveUnitId);
        if (_activeUnit.id == effectiveUnitId) {
          ResidentDashboardCache.remember(_userSession, _activeUnit, data);
        }
      } else if (response.statusCode >= 500 &&
          _activeUnit.id == effectiveUnitId) {
        _restoreResidentDashboardCache(effectiveUnitId);
      } else if (response.statusCode < 500) {
        residentDashboardLoad.markAnswered(effectiveUnitId);
        notifyListeners();
      }
      if (_currentManagedSite?.id.isNotEmpty == true) {
        fetchReconciliationQueue(_currentManagedSite!.id);
      }
    } catch (e) {
      debugPrint('Dashboard live sync offline fallback: $e');
      if (_activeUnit.id == effectiveUnitId) {
        _restoreResidentDashboardCache(effectiveUnitId);
      }
    }
  }

  /// Signs an owner of several flats in on the one with the oldest open debt.
  /// False when nothing changed, also when that flat could not be loaded.
  Future<bool> _openIndebtedFlat(List<MyUnit> flats) async {
    final signedInOn = _activeUnit;
    final flat = residentDashboardLoad.takeOpeningFlat(signedInOn.id, flats);
    if (flat == null) return false;
    _activeUnit = signedInOn.viewing(flat);
    await fetchResidentDashboard(flat.unitId);
    if (_activeUnit.id != flat.unitId || residentDashboardLoad.isAnswered(flat.unitId)) return true;
    _activeUnit = signedInOn;
    return false;
  }

  void _restoreResidentDashboardCache(String unitId) {
    final cached = ResidentDashboardCache.readSnapshot(_userSession,
        siteId: _activeUnit.siteId, unitId: unitId);
    if (cached != null) _applySnapshot(cached);
  }

  void _applySnapshot(ResidentDashboardSnapshot s, {bool updateUnit = true}) {
    _capitalDues = s.capitalDues;
    residentDashboardLoad.myUnits = s.myUnits;
    if (isHomeResident && !_isOffline) {
      unawaited(fetchResidentCapitalProjects(_activeUnit.siteId));
    }
    // A unit without announcements must not keep the previous unit's text.
    _announcementTitle = s.announcementTitle ?? _emptyAnnouncementTitle;
    _announcementContent = s.announcementContent ?? _emptyAnnouncementContent;
    _announcementCount = s.announcementCount;
    if (updateUnit) _activeUnit = s.applyToUnit(_activeUnit);
    if (updateUnit &&
        (_userSession.role == UserRole.homeOwner || isHomeResident) &&
        _activeUnit.displayLabel.isNotEmpty) {
      _userSession = _userSession.copyWith(unitName: _activeUnit.displayLabel);
    }
    _duesList = s.dues;
    if (_duesList.isEmpty) {
      _managerDuesList = [];
      _zeroFlatLedger();
    }
    if (s.transactions != null) {
      _accountTransactions = s.transactions!;
    }
    notifyListeners();
  }

  /// Pristine zero-debt manager figures.
  void _zeroFlatLedger() {
    _flatsList = _flatsList.map((f) => f.copyWith(
      amountDue: Decimal.zero,
      billedAmount: Decimal.zero,
      collectedAmount: Decimal.zero,
      isPaid: true,
      daysOverdue: 0,
      paidDateStr: null,
    )).toList();
    _monthlyFlats.clear();
    _collectionSummary = ComplexCollectionSummary.zero(
      totalUnitsCount: _flatsList.length,
    );
  }

  Future<void> fetchReconciliationQueue([String? siteId, int? requestGeneration]) async {
    String? effectiveSiteId = siteId ?? (_currentManagedSite?.id ?? (_activeUnit.siteId.isNotEmpty ? _activeUnit.siteId : (_saasSites.isNotEmpty ? _saasSites.first.id : null)));
    if (effectiveSiteId == null || effectiveSiteId.isEmpty) {
      if (!isTestMode) {
        await fetchSiteManagerOverview();
        effectiveSiteId = _currentManagedSite?.id;
      }
    }
    if (effectiveSiteId == null || effectiveSiteId.isEmpty) return;
    if (!isTestMode && _siteBankAccount == null) {
      unawaited(fetchBankAccount(effectiveSiteId, requestGeneration));
    }
    try {
      final url = Uri.parse('${ApiClient.baseUrl}/api/v1/bank/statements/reconciliation-queue?site_id=$effectiveSiteId');
      final response = await ApiClient.get(url).timeout(const Duration(seconds: 5));
      if (response.statusCode == 200 && _isCurrentOverviewRequest(requestGeneration, _siteManagerOverviewRequestGeneration)) {
        final list = json.decode(utf8.decode(response.bodyBytes)) as List<dynamic>?;
        if (list != null) {
          final liveItems = list.map((item) => ReconciliationQueueItem.fromJson(item as Map<String, dynamic>)).toList();
          for (final liveItem in liveItems) {
            if (liveItem.isApproved && liveItem.transaction.transactionId.isNotEmpty) {
              _processedTransactionIds.add(liveItem.transaction.transactionId);
            }
          }
          if (!isTestMode) {
            _reconciliationQueue = ReconciliationController.mergeQueue(
              liveItems: liveItems,
              localItems: _reconciliationQueue,
            );
            notifyListeners();
          } else {
            bool added = false;
            for (final liveItem in liveItems) {
              final exists = _reconciliationQueue.any((q) => q.matchId == liveItem.matchId);
              if (!exists) {
                _reconciliationQueue.insert(0, liveItem);
                added = true;
              }
            }
            if (added) {
              notifyListeners();
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Reconciliation queue fetch error: $e');
    }
  }

  Future<void> fetchSiteManagerOverview({String? siteId, String? period, bool includeAncillaryData = true}) async {
    // SITE_MANAGE is the site manager's; an auditor or resident would only get 403.
    if (isTestMode || _userSession.role != UserRole.siteManager) return;
    final requestGeneration = ++_siteManagerOverviewRequestGeneration;
    residentsController.isLoadingHomeOwners = false;
    notifyListeners();
    try {
      final queryParams = <String, String>{};
      if (siteId != null && siteId.isNotEmpty) queryParams['site_id'] = siteId;
      if (period != null && period.isNotEmpty) queryParams['period'] = period;
      final uri = ApiClient.uri('/api/v1/site-admin/overview', queryParams);
      final response = await ApiClient.get(uri).timeout(const Duration(seconds: 2));
      if (response.statusCode != 200 || !_isCurrentOverviewRequest(requestGeneration, _siteManagerOverviewRequestGeneration)) return;
      final data = json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final overview = parseSiteManagerOverview(
        data,
        currentSite: _currentManagedSite,
        currentFlatCount: _flatsList.length,
      );
      if (includeAncillaryData && overview.siteId.isNotEmpty) {
        await fetchPendingRegistrations(siteId: overview.siteId, requestGeneration: requestGeneration);
      }
      if (!_isCurrentOverviewRequest(requestGeneration, _siteManagerOverviewRequestGeneration)) return;
      if (_currentManagedSite?.id != overview.siteId) _homeOwners = []; // Clear old rows before switching sites.
      if (_currentManagedSite?.id != overview.siteId) {
        residentsController.homeOwnersError = null;
      }
      _currentManagedSite = overview.managedSite;
      if (overview.managedSites != null) _managedSitesList = overview.managedSites!;
      _availableDuesMonths
        ..clear()
        ..addAll(overview.availablePeriods);
      _selectedDuesMonth = overview.selectedPeriod;
      if (overview.flats != null) {
        _flatsList = overview.flats!;
        _monthlyFlats[_selectedDuesMonth] = List.from(_flatsList);
      }
      if (overview.summary != null) {
        final derived = overview.flats != null
            ? summarizeFlats(overview.flats!)
            : null;
        _collectionSummary = derived == null
            ? overview.summary!
            : overview.summary!.copyWith(
                olderDebtTotal: derived.olderDebtTotal,
                totalDebtUnitsCount: derived.totalDebtUnitsCount,
                overdueUnitsCount: derived.overdueUnitsCount,
                unpaidUnitsCount: derived.unpaidUnitsCount,
              );
      }
      if (includeAncillaryData && overview.siteId.isNotEmpty) {
        final ancillaryFetches = [
          () => fetchBankAccount(overview.siteId, requestGeneration),
          () => fetchReconciliationQueue(overview.siteId, requestGeneration),
          () => fetchHouseTypes(siteId: overview.siteId, requestGeneration: requestGeneration),
          () => fetchBlocks(siteId: overview.siteId, requestGeneration: requestGeneration),
          () => fetchHomeOwners(siteId: overview.siteId, requestGeneration: requestGeneration),
        ];
        for (final fetch in ancillaryFetches) {
          if (!_isCurrentOverviewRequest(requestGeneration, _siteManagerOverviewRequestGeneration)) return;
          await fetch();
        }
      }

      if (_userSession.role == UserRole.siteManager && _isCurrentOverviewRequest(requestGeneration, _siteManagerOverviewRequestGeneration)) {
        _userSession = _userSession.copyWith(
          siteName: overview.siteName,
          fullName: overview.managerName.isNotEmpty ? overview.managerName : _userSession.fullName,
          email: overview.managerEmail.isNotEmpty ? overview.managerEmail : _userSession.email,
        );
      }
      if (_isCurrentOverviewRequest(requestGeneration, _siteManagerOverviewRequestGeneration)) notifyListeners();
    } catch (e) {
      debugPrint('fetchSiteManagerOverview offline fallback: $e');
    }
  }

  Future<void> changeManagedSite(String siteId) async {
    await fetchSiteManagerOverview(siteId: siteId, period: _selectedDuesMonth);
  }

  Future<void>? _saasSitesLoad;

  /// Initial-load entry point: callers that arrive while a load is running (sign
  /// in, screen mount) share it. After a mutation call [fetchSaasSites].
  Future<void> loadSaasSites() =>
      _saasSitesLoad ??= fetchSaasSites().whenComplete(() => _saasSitesLoad = null);

  Future<void> fetchSaasSites() async {
    if (isTestMode) return;
    unawaited(fetchSaasStats());
    try {
      final url = ApiClient.uri('/api/v1/saas/sites');
      final response = await ApiClient.get(url).timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(utf8.decode(response.bodyBytes));
        _saasSites = data.map<TenantSiteItem>((item) {
          final addr = item['address']?.toString() ?? '';
          final city = addr.contains(',') ? addr.split(',').last.trim() : '';
          final blocksJson = item['blocks'] as List<dynamic>?;
          final blocks = blocksJson != null && blocksJson.isNotEmpty
              ? blocksJson.map((e) => e.toString()).toList()
              : const <String>[];
          return TenantSiteItem(
            id: item['site_id'] as String? ?? '',
            name: item['site_name'] as String? ?? '',
            city: city,
            address: addr,
            status: item['status'] as String? ?? 'ACTIVE',
            planType: item['plan_type'] as String? ?? 'STANDARD',
            totalUnits: (item['total_units'] as num?)?.toInt() ?? 0,
            monthlyCollectionVolume: readDecimal(item, 'monthly_dues_volume'),
            collectedAmount: readDecimal(item, 'collected_amount'),
            overdueAmount: readDecimal(item, 'overdue_amount'),
            adminName: item['primary_manager_name'] as String? ?? '',
            adminEmail: item['primary_manager_email'] as String? ?? '',
            adminPhone: item['primary_manager_phone'] as String? ?? '',
            adminCredential: ManagerCredential.fromSiteJson(item),
            actionCount: (item['total_units'] as num?)?.toInt() ?? 0,
            blocks: blocks,
          );
        }).toList();
        _managedSitesList = List.from(_saasSites);
        if (_currentManagedSite == null && _saasSites.isNotEmpty) {
          _currentManagedSite = _saasSites.first;
        }
        notifyListeners();
      }
    } catch (e) {
      debugPrint('fetchSaasSites error: $e');
    }
  }

  Future<void> fetchSaasStats() async {
    if (isTestMode) return;
    try {
      final url = ApiClient.uri('/api/v1/saas/stats');
      final response = await ApiClient.get(url).timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        final data = json.decode(utf8.decode(response.bodyBytes));
        if (data is Map<String, dynamic>) {
          _saasStats = SaasGlobalStats.fromJson(data);
          notifyListeners();
        }
      }
    } catch (e) {
      AppLogger.warn('fetchSaasStats error: $e', tag: 'SaaS');
    }
  }

  /// Fetches active development users from `/api/v1/dev/users` for quick login.
  Future<void> fetchDevUsers() async {
    if (isTestMode) return;
    try {
      final url = ApiClient.uri('/api/v1/dev/users');
      final response = await ApiClient.get(url).timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(utf8.decode(response.bodyBytes));
        _devUsers = data
            .whereType<Map<String, dynamic>>()
            .map((item) {
              try {
                return DevQuickUser.fromJson(item);
              } catch (_) {
                return null;
              }
            })
            .whereType<DevQuickUser>()
            .where((u) => u.email.isNotEmpty)
            .toList(growable: false);
      }
    } catch (e) {
      AppLogger.warn('fetchDevUsers error: $e', tag: 'Auth');
    } finally {
      _devUsersLoaded = true;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> accrueMonthlyDues({
    required String period,
    String? siteId,
    Decimal? amount,
    DateTime? dueDate,
  }) async {
    final effectiveSiteId = (siteId != null && siteId.isNotEmpty)
        ? siteId
        : (_currentManagedSite?.id.isNotEmpty == true
            ? _currentManagedSite!.id
            : (_activeUnit.siteId.isNotEmpty ? _activeUnit.siteId : (_saasSites.isNotEmpty ? _saasSites.first.id : '1')));
    final url = ApiClient.uri('/api/v1/dues/accrue-period');
    // No amount: the server charges each unit its operating-budget share, else
    // its house-type tariff. A typed amount is only sent when the caller has one.
    final dt = dueDate ?? DateTime.now();
    final formattedDueDate =
        "${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}";

    if (isTestMode) {
      if (!_availableDuesMonths.contains(period)) {
        _availableDuesMonths.insert(0, period);
      }
      _selectedDuesMonth = period;
      if (!_monthlyFlats.containsKey(period)) {
        _monthlyFlats[period] = _flatsList.map<FlatPaymentStatus>((f) {
          final isSettled = f.id == _activeUnit.id && _activeUnit.hasAdvancePayment;
          return f.copyWith(
            amountDue: isSettled ? Decimal.zero : (amount ?? f.billedAmount),
            billedAmount: amount ?? f.billedAmount,
            collectedAmount: isSettled ? (amount ?? f.billedAmount) : Decimal.zero,
            isPaid: isSettled,
            daysOverdue: 0,
          );
        }).toList();
        _flatsList = List<FlatPaymentStatus>.from(_monthlyFlats[period]!);
      }
      _syncCollectionSummaryForMonth(period);
      notifyListeners();
      return {
        'site_id': effectiveSiteId,
        'period': period,
        'total_units_accrued': _flatsList.length,
        'newly_accrued_units_count': _flatsList.length,
        'auto_settled_units_count': 0,
        'total_amount_accrued':
            _flatsList.fold<Decimal>(Decimal.zero, (sum, f) => sum + f.amountDue),
        'total_amount_offset_from_advance': Decimal.zero,
        'already_accrued': false,
        'message': "'$period' dönemi için aidat tahakkuk ettirildi.",
      };
    }

    try {
      final response = await ApiClient.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'site_id': effectiveSiteId,
          'period': period,
          if (amount != null) 'amount': amount.toString(),
          'due_date': formattedDueDate,
        }),
      ).timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final data = json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;

        // Refresh resident dashboard state
        if (_activeUnit.id.isNotEmpty) {
          await fetchResidentDashboard(_activeUnit.id);
        }
        await fetchSiteManagerOverview(siteId: effectiveSiteId, period: period);

        if (!_availableDuesMonths.contains(period)) {
          _availableDuesMonths.insert(0, period);
        }
        _selectedDuesMonth = period;
        // The flats and the summary of the period come from the overview just
        // fetched: each unit shows the amount the server actually charged it.

        notifyListeners();
        return data;
      } else {
        final errText = utf8.decode(response.bodyBytes, allowMalformed: true);
        return {
          'success': false,
          'error': 'Dönem aidatı tahakkuk ettirilemedi: ${response.statusCode} - $errText',
          'message': extractErrorMessage(
            response,
            fallback: 'İşlem başarısız: Sunucu ${response.statusCode} döndürdü.',
          ),
        };
      }
    } catch (e) {
      debugPrint('accrueMonthlyDues remote error: $e');
      return {
        'success': false,
        'error': 'Dönem aidatı tahakkuk ettirilemedi: $e',
        'message': AppStrings.userErrorMessage(e),
      };
    }
  }

  Future<Map<String, dynamic>> createDuesPeriod({
    required String periodName,
    required DateTime dueDate,
    String? siteId,
  }) async {
    final effectiveSiteId = siteId != null && siteId.isNotEmpty
        ? siteId
        : (_currentManagedSite?.id.isNotEmpty == true
            ? _currentManagedSite!.id
            : (_activeUnit.siteId.isNotEmpty ? _activeUnit.siteId : (_saasSites.isNotEmpty ? _saasSites.first.id : '1')));
    final url = ApiClient.uri('/api/v1/dues/periods');
    final formattedDueDate =
        "${dueDate.year.toString().padLeft(4, '0')}-${dueDate.month.toString().padLeft(2, '0')}-${dueDate.day.toString().padLeft(2, '0')}";

    if (!_availableDuesMonths.contains(periodName)) {
      _availableDuesMonths.insert(0, periodName);
    }
    _selectedDuesMonth = periodName;

    if (isTestMode) {
      notifyListeners();
      return {
        'status': 'SUCCESS',
        'id': 'PER-test',
        'site_id': effectiveSiteId,
        'period_name': periodName,
        'due_date': formattedDueDate,
      };
    }

    try {
      final response = await ApiClient.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'site_id': effectiveSiteId,
          'period_name': periodName,
          'due_date': formattedDueDate,
        }),
      ).timeout(const Duration(seconds: 4));

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        await fetchSiteManagerOverview(siteId: effectiveSiteId, period: periodName);
        notifyListeners();
        return {'status': 'SUCCESS', 'data': data};
      }
    } catch (_) {}

    notifyListeners();
    return {'status': 'SUCCESS', 'period_name': periodName};
  }

  /// Switches to the opposite of what is shown now and saves the choice.
  void toggleTheme() => _themeStore.toggleTheme();

  /// Real connectivity change reported by the platform (browser or native).
  void setNetworkOffline(bool offline) {
    if (!offline &&
        _restoredFromOfflineCache &&
        ApiClient.accessToken == null &&
        !isTestMode) {
      _restoredFromOfflineCache = false;
      _isOffline = false;
      _isAuthenticated = false;
      _lastSyncTime = 'Az önce';
      _authMessage = 'Bağlantı sağlandı. Devam etmek için tekrar giriş yapın.';
      notifyListeners();
      return;
    }
    if (_isOffline == offline) return;
    toggleOfflineMode(offline);
  }

  /// Developer simulation of an offline session (dev tools only).
  void toggleOfflineMode(bool offline) {
    _isOffline = offline;
    _lastSyncTime = offline ? 'Çevrimdışı önbellekten yüklendi' : 'Az önce';
    notifyListeners();
  }

  void setFlatFilter(String filter) {
    _flatFilter = filter;
    notifyListeners();
  }

  void switchSessionRole(UserRole role, {AuthProvider? provider, SiteAdminActivePath? adminPath}) {
    // Simulated roles must never replace an authenticated server profile.
    if (!isTestMode) return;
    _userSession = _createSession(role, provider ?? _userSession.authProvider);
    if (role == UserRole.siteManager && adminPath != null) {
      _siteAdminPath = adminPath;
    }
    if (role == UserRole.saasAdmin) {
      loadSaasSites();
    } else if (role == UserRole.siteManager) {
      if (_currentManagedSite == null) {
        attachCurrentManagedSiteForUser(email: _userSession.email);
      }
      fetchSiteManagerOverview(siteId: _currentManagedSite?.id, period: _selectedDuesMonth);
    } else if (role == UserRole.homeOwner || role == UserRole.homeResident) {
      if (_activeUnit.id.isEmpty) {
        attachActiveUnitForUser(email: _userSession.email);
      }
      if (_activeUnit.id.isNotEmpty) {
        fetchResidentDashboard(_activeUnit.id);
      } else if (!isTestMode) {
        fetchSiteManagerOverview().then((_) {
          final firstUnit = _flatsList.isNotEmpty ? _flatsList.first : null;
          if (firstUnit != null && firstUnit.id.isNotEmpty) {
            fetchResidentDashboard(firstUnit.id);
          }
        });
      }
    }
    notifyListeners();
  }

  // Payment Tracking & Unified Treasury Streams (STORY-09-01 .. STORY-09-07)
  PaymentStreamResponseDto? get paymentStream => paymentsController.paymentStream;
  Object? get paymentStreamError => paymentsController.paymentStreamError;
  DebtAgingReportDto? get debtAgingReport => paymentsController.debtAgingReport;
  Object? get debtAgingError => paymentsController.debtAgingError;
  bool get isDebtAgingLoading => paymentsController.isDebtAgingLoading;
  PaymentReceiptDto? get selectedReceipt => paymentsController.selectedReceipt;
  bool get isPaymentStreamLoading => paymentsController.isPaymentStreamLoading;
  int _siteManagerOverviewRequestGeneration = 0;

  // ---------------------------------------------------------------------------
  // EPIC-10: Capital Expenditure & Fixtures (Demirbaş Yönetimi) State & Methods
  // ---------------------------------------------------------------------------
  List<CapitalProjectItem> get capitalProjects => capitalProjectsController.capitalProjects;
  CapitalProjectItem? get activeCapitalProject => capitalProjectsController.activeCapitalProject;
  List<CapitalProjectInstallmentItem> get capitalInstallments => capitalProjectsController.capitalInstallments;
  List<CapitalContractorDisbursementItem> get capitalDisbursements => capitalProjectsController.capitalDisbursements;
  List<UnitCapitalShareItem> get unitCapitalShares => capitalProjectsController.unitCapitalShares;
  bool get isLoadingCapitalProjects => capitalProjectsController.isLoadingCapitalProjects;
  String? get capitalProjectError => capitalProjectsController.capitalProjectError;

  @visibleForTesting
  void setCapitalProjectsForTesting(List<CapitalProjectItem> projects) {
    capitalProjectsController.setCapitalProjectsForTesting(projects);
  }

}
