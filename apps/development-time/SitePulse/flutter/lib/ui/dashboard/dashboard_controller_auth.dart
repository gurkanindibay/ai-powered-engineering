part of 'dashboard_controller.dart';

/// Authentication, user sessions, credentials and site lifecycle management.
extension DashboardControllerAuth on DashboardController {
  void loginAs({
    required UserRole role,
    SiteAdminActivePath? adminPath,
    AuthProvider provider = AuthProvider.local,
  }) {
    if (!isTestMode) return;
    switchSessionRole(role, provider: provider, adminPath: adminPath);
    _isAuthenticated = true;
    _authMessage = '${role.displayName} olarak giriş yapıldı.';
    if (role == UserRole.saasAdmin) {
      loadSaasSites();
    }
    notify();
  }

  void logout() {
    unawaited(ApiClient.logout());
    ResidentDashboardCache.clear();
    if (kE2E) writePreference(DashboardController._e2eSessionKey, null);
    _userSession = _userSession.copyWith(permissions: const []);
    _restoredFromOfflineCache = false;
    _isAuthenticated = false;
    _authMessage = null;
    _lastSiteRegistrationError = null;
    _provisionedCredentials = null;
    _provisionedHomeOwner = null;
    _clearSessionAndSiteData();
    notify();
  }

  void _clearSessionAndSiteData() {
    _activeUnit = ApartmentUnit.empty;
    residentDashboardLoad.reset();
    _managerUnit = ApartmentUnit.empty;
    _duesList = [];
    _managerDuesList = [];
    _flatsList = [];
    _monthlyFlats.clear();
    _availableDuesMonths.clear();
    _duesPeriods = null;
    _selectedDuesMonth = '';
    _pendingRegistrations = [];
    _reconciliationQueue = [];
    _accountTransactions = [];
    residentsController.unitResidents = [];
    residentsController.managerResidents = [];
    residentsController.unitInviteInfo = null;
    _collectionSummary = ComplexCollectionSummary.zero();
    _homeOwners = [];
    _siteBankAccount = null;
    _currentManagedSite = null;
    _managedSitesList = [];
    capitalProjectsController.clear();
    paymentsController.clear(notify: false);
    _restoredFromOfflineCache = false;
    _userSession = _createSession(UserRole.homeOwner, AuthProvider.local);
  }

  void clearAllLoginCache() {
    _provisionedCredentials = null;
    _provisionedHomeOwner = null;
    _authMessage = null;
    _lastSiteRegistrationError = null;
    notify();
  }

  void setSiteAdminPath(SiteAdminActivePath path) {
    _siteAdminPath = path;
    notify();
  }

  void toggleSiteAdminPath() {
    if (_siteAdminPath == SiteAdminActivePath.managerCockpit) {
      setSiteAdminPath(SiteAdminActivePath.myFlatOwner);
    } else {
      setSiteAdminPath(SiteAdminActivePath.managerCockpit);
    }
  }

  void attachActiveUnitForUser({required String email, String? siteId, String? siteName, String? unitId, bool fetchDashboard = true}) {
    _activeUnit = ApartmentUnit.empty;
    final resolvedSiteId = siteId ?? _currentManagedSite?.id ?? '';
    final resolvedSiteName = (siteName != null && siteName.isNotEmpty) ? siteName : (_currentManagedSite?.name ?? 'Sitemiz');
    if (unitId != null && unitId.isNotEmpty) {
      final ho = _homeOwners.cast<HomeOwnerItem?>().firstWhere((h) => h?.unitId == unitId, orElse: () => null);
      if (ho != null) {
        _activeUnit = ApartmentUnit(
          id: ho.unitId.isNotEmpty ? ho.unitId : 'unit-${ho.unitNo}', siteId: resolvedSiteId, siteName: resolvedSiteName,
          block: ho.block, unitNo: ho.unitNo, floor: ((ho.unitNo - 1) ~/ 4) + 1, landShare: 1,
          ownerName: ho.ownerFullName, tenantName: ho.tenantFullName ?? '', virtualIban: ho.virtualIban, advancePayment: Decimal.zero,
        );
        if (fetchDashboard) fetchResidentDashboard(_activeUnit.id);
        return;
      }
      final flat = _flatsList.cast<FlatPaymentStatus?>().firstWhere((f) => f?.id == unitId, orElse: () => null);
      _activeUnit = flat != null
          ? ApartmentUnit(
              id: flat.id, siteId: resolvedSiteId, siteName: resolvedSiteName,
              block: flat.block, unitNo: flat.unitNo, floor: ((flat.unitNo - 1) ~/ 4) + 1, landShare: 1,
              ownerName: flat.residentLabel, tenantName: '', virtualIban: flat.virtualIban, advancePayment: Decimal.zero,
            )
          : ApartmentUnit(
              id: unitId, siteId: resolvedSiteId, siteName: resolvedSiteName,
              block: '', unitNo: 0, floor: 0, landShare: 1, ownerName: email, tenantName: '', advancePayment: Decimal.zero,
            );
      if (fetchDashboard) fetchResidentDashboard(_activeUnit.id);
      return;
    }

    // 2. Match by email in _homeOwners
    final ho = _homeOwners.cast<HomeOwnerItem?>().firstWhere(
      (h) => h?.email.toLowerCase() == email.toLowerCase() || h?.tenantEmail?.toLowerCase() == email.toLowerCase(),
      orElse: () => null,
    );
    if (ho != null) {
      _activeUnit = ApartmentUnit(
        id: ho.unitId.isNotEmpty ? ho.unitId : 'unit-${ho.unitNo}',
        siteId: siteId ?? _currentManagedSite?.id ?? '',
        siteName: _currentManagedSite?.name ?? 'Sitemiz',
        block: ho.block,
        unitNo: ho.unitNo,
        floor: ((ho.unitNo - 1) ~/ 4) + 1,
        landShare: 1,
        ownerName: ho.ownerFullName,
        tenantName: ho.tenantFullName ?? '',
        virtualIban: ho.virtualIban,
        advancePayment: Decimal.zero,
      );
      if (fetchDashboard) fetchResidentDashboard(_activeUnit.id);
      return;
    }

    // 3. Match by provisioned homeowner
    if (_provisionedHomeOwner != null && _provisionedHomeOwner!.email.toLowerCase() == email.toLowerCase()) {
      _activeUnit = ApartmentUnit(
        id: 'unit-${_provisionedHomeOwner!.unitNo}',
        siteId: siteId ?? _currentManagedSite?.id ?? '',
        siteName: _currentManagedSite?.name ?? 'Sitemiz',
        block: _provisionedHomeOwner!.block,
        unitNo: _provisionedHomeOwner!.unitNo,
        floor: ((_provisionedHomeOwner!.unitNo - 1) ~/ 4) + 1,
        landShare: 1,
        ownerName: _provisionedHomeOwner!.ownerName,
        tenantName: '',
        advancePayment: Decimal.zero,
      );
      if (fetchDashboard) fetchResidentDashboard(_activeUnit.id);
      return;
    }

    // 4. Match by flatsList
    if (_flatsList.isNotEmpty) {
      final f = _flatsList.cast<FlatPaymentStatus?>().firstWhere(
        (flat) => flat?.residentName.toLowerCase() == email.toLowerCase(),
        orElse: () => null,
      );
      if (f != null) {
        _activeUnit = ApartmentUnit(
          id: f.id,
          siteId: siteId ?? _currentManagedSite?.id ?? '',
          siteName: _currentManagedSite?.name ?? 'Sitemiz',
          block: f.block,
          unitNo: f.unitNo,
          floor: ((f.unitNo - 1) ~/ 4) + 1,
          landShare: 1,
          ownerName: f.residentName,
          tenantName: '',
          virtualIban: f.virtualIban,
          advancePayment: Decimal.zero,
        );
        if (fetchDashboard) fetchResidentDashboard(_activeUnit.id);
        return;
      }
    }

    _activeUnit = ApartmentUnit.empty;

    // 5. If no units matched, fetch overview to check remote
    if (!isTestMode) {
      fetchSiteManagerOverview(siteId: siteId).then((_) {
        if (_flatsList.isNotEmpty && _activeUnit.id.isEmpty) {
          final f = _flatsList.cast<FlatPaymentStatus?>().firstWhere(
            (flat) => flat?.residentName.toLowerCase() == email.toLowerCase(),
            orElse: () => null,
          );
          if (f != null) {
            _activeUnit = ApartmentUnit(
              id: f.id,
              siteId: siteId ?? _currentManagedSite?.id ?? '',
              siteName: _currentManagedSite?.name ?? 'Sitemiz',
              block: f.block,
              unitNo: f.unitNo,
              floor: ((f.unitNo - 1) ~/ 4) + 1,
              landShare: 1,
              ownerName: f.residentName,
              tenantName: '',
              virtualIban: f.virtualIban,
              advancePayment: Decimal.zero,
            );
            fetchResidentDashboard(_activeUnit.id);
            notify();
          }
        }
      });
    }
  }

  void attachCurrentManagedSiteForUser({required String email, String? siteId}) {
    if (siteId != null && siteId.isNotEmpty) {
      final s = _saasSites.cast<TenantSiteItem?>().firstWhere(
        (site) => site?.id == siteId,
        orElse: () => null,
      );
      if (s != null) {
        _currentManagedSite = s;
        return;
      }
    }
    final s = _saasSites.cast<TenantSiteItem?>().firstWhere(
      (site) => site?.adminEmail.toLowerCase() == email.toLowerCase(),
      orElse: () => null,
    );
    if (s != null) {
      _currentManagedSite = s;
      return;
    }
    if (_provisionedCredentials != null && _provisionedCredentials!.adminEmail.toLowerCase() == email.toLowerCase()) {
      _currentManagedSite = TenantSiteItem(
        id: _provisionedCredentials!.siteId,
        name: _provisionedCredentials!.siteName,
        city: 'İstanbul',
        address: '',
        status: 'ACTIVE',
        planType: _provisionedCredentials!.planType,
        totalUnits: 0,
        monthlyCollectionVolume: Decimal.zero,
        adminName: _provisionedCredentials!.adminName,
        adminEmail: _provisionedCredentials!.adminEmail,
        adminPhone: '',
        actionCount: 0,
      );
      return;
    }
    if (_saasSites.isNotEmpty) {
      _currentManagedSite = _saasSites.first;
    }
  }

  void loginAsHomeOwner(HomeOwnerItem owner) {
    if (!isTestMode) return;
    _activeUnit = ApartmentUnit(
      id: owner.unitId.isNotEmpty ? owner.unitId : 'unit-${owner.unitNo}',
      siteId: _currentManagedSite?.id ?? '',
      siteName: _currentManagedSite?.name ?? 'Sitemiz',
      block: owner.block,
      unitNo: owner.unitNo,
      floor: ((owner.unitNo - 1) ~/ 4) + 1,
      landShare: 1,
      ownerName: owner.ownerFullName,
      tenantName: owner.tenantFullName ?? '',
      virtualIban: owner.virtualIban,
      advancePayment: Decimal.zero,
    );
    _userSession = _createSession(
      UserRole.homeOwner,
      AuthProvider.local,
      customName: owner.ownerFullName,
      customEmail: owner.email,
      customPhone: owner.phone,
    );
    _isAuthenticated = true;
    _authMessage = '${owner.ownerFullName} (${unitLabel(owner.block, owner.unitNo)}) olarak giriş yapıldı.';
    fetchResidentDashboard(_activeUnit.id);
    notify();
  }

  void loginAsProvisionedHomeOwner() {
    if (!isTestMode) return;
    if (_provisionedHomeOwner == null) return;
    final p = _provisionedHomeOwner!;
    _activeUnit = ApartmentUnit(
      id: 'unit-${p.unitNo}',
      siteId: _currentManagedSite?.id ?? '',
      siteName: _currentManagedSite?.name ?? 'Sitemiz',
      block: p.block,
      unitNo: p.unitNo,
      floor: ((p.unitNo - 1) ~/ 4) + 1,
      landShare: 1,
      ownerName: p.ownerName,
      tenantName: '',
      advancePayment: Decimal.zero,
    );
    _userSession = _createSession(
      UserRole.homeOwner,
      AuthProvider.local,
      customName: p.ownerName,
      customEmail: p.email,
      customPhone: p.phone,
    );
    _isAuthenticated = true;
    _authMessage = '${p.ownerName} (${unitLabel(p.block, p.unitNo)}) olarak giriş yapıldı.';
    fetchResidentDashboard(_activeUnit.id);
    notify();
  }

  void loginAsSiteManager(TenantSiteItem site, {SiteAdminActivePath? adminPath}) {
    if (!isTestMode) return;
    _currentManagedSite = site;
    if (adminPath != null) {
      _siteAdminPath = adminPath;
    }
    _userSession = _createSession(
      UserRole.siteManager,
      AuthProvider.local,
      customName: site.adminName,
      customEmail: site.adminEmail,
      customPhone: site.adminPhone,
    );
    _isAuthenticated = true;
    _authMessage = '${site.name} Yöneticisi (${site.adminName}) olarak giriş yapıldı.';
    fetchSiteManagerOverview(siteId: site.id, period: _selectedDuesMonth);
    notify();
  }

  void loginAsProvisionedSiteManager({SiteAdminActivePath? adminPath}) {
    if (!isTestMode) return;
    if (_provisionedCredentials == null) return;
    final p = _provisionedCredentials!;
    final site = TenantSiteItem(
      id: p.siteId,
      name: p.siteName,
      city: 'İstanbul',
      address: '',
      status: 'ACTIVE',
      planType: p.planType,
      totalUnits: 0,
      monthlyCollectionVolume: Decimal.zero,
      adminName: p.adminName,
      adminEmail: p.adminEmail,
      adminPhone: '',
      actionCount: 0,
    );
    loginAsSiteManager(site, adminPath: adminPath);
  }

  /// Applies an authenticated server `/auth/login` or `/dev/login` payload.
  Future<bool> _applyServerAuthResponse(
    Map<String, dynamic> data,
    String email, {
    SiteAdminActivePath? adminPath,
    String? successMessagePrefix,
  }) async {
    final userData = data['user'] as Map<String, dynamic>?;
    if (userData == null || userData.isEmpty) {
      throw const FormatException('Missing server profile');
    }
    ApiClient.setSession(data);

    if (adminPath != null) {
      _siteAdminPath = adminPath;
    }

    final resolvedRole = await _openServerUser(userData, email, AuthProvider.local);
    _restoredFromOfflineCache = false;
    _isAuthenticated = true;
    final prefix = successMessagePrefix ?? 'Giriş yapıldı';
    _authMessage = '$prefix (${resolvedRole.displayName}).';
    notify();
    return true;
  }

  /// Signs in as a development user via `/api/v1/dev/login` (dev builds only).
  Future<bool> devLogin(
    String email, {
    SiteAdminActivePath? adminPath,
  }) async {
    if (isTestMode || email.trim().isEmpty) return false;
    final trimmedEmail = email.trim();
    try {
      final url = ApiClient.uri('/api/v1/dev/login');
      final response = await ApiClient.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: json.encode({'email': trimmedEmail}),
      ).timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final data = json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        return await _applyServerAuthResponse(
          data,
          trimmedEmail,
          adminPath: adminPath,
          successMessagePrefix: 'Hızlı giriş yapıldı',
        );
      }
      _authMessage = 'Hızlı giriş yapılamadı (Sunucu yanıt kodu: ${response.statusCode}).';
      notify();
      return false;
    } catch (e) {
      ApiClient.clearSession();
      _isAuthenticated = false;
      AppLogger.warn('devLogin backend call error: $e', tag: 'Auth');
      _authMessage = 'Sunucuya bağlanılamadı. Lütfen internet bağlantınızı kontrol edip tekrar deneyin.';
      notify();
      return false;
    }
  }

  /// Acts as another role or site this account holds, without signing in again.
  /// Everything loaded for the previous profile is dropped first.
  Future<bool> switchProfile(
    String siteId,
    UserRole role, {
    ProfessionalRepository? repository,
  }) async {
    final repo = repository ?? RepositoryRegistry.professionals();
    try {
      await repo.switchProfile(siteId, role);
      final user = await repo.currentUser();
      final provider = _userSession.authProvider;
      final email = user['email']?.toString() ?? _userSession.email;
      ResidentDashboardCache.clear();
      _clearSessionAndSiteData();
      _siteAdminPath = SiteAdminActivePath.managerCockpit;
      final resolvedRole = await _openServerUser(user, email, provider);
      _authMessage = '${resolvedRole.displayName} olarak devam ediyorsunuz.';
      notify();
      return true;
    } catch (error, stackTrace) {
      AppLogger.warn('Profile switch failed', tag: 'Auth', error: error, stackTrace: stackTrace);
      return false;
    }
  }

  /// Refreshes the active session from `/api/v1/auth/me` after role or term changes.
  Future<void> refreshSession({ProfessionalRepository? repository}) async {
    final repo = repository ?? RepositoryRegistry.professionals();
    try {
      final user = await repo.currentUser();
      final email = user['email']?.toString() ?? _userSession.email;
      ResidentDashboardCache.clear();
      _clearSessionAndSiteData();
      _siteAdminPath = SiteAdminActivePath.managerCockpit;
      final resolvedRole = await _openServerUser(user, email, AuthProvider.tryFromApi(user['auth_provider']) ?? _userSession.authProvider);
      _isAuthenticated = true;
      _authMessage = '${resolvedRole.displayName} olarak devam ediyorsunuz.';
      notify();
    } catch (_) {
      logout();
    }
  }

  /// Loads what the server's `user` may see and makes it the session.
  Future<UserRole> _openServerUser(
    Map<String, dynamic> user,
    String email,
    AuthProvider provider,
  ) async {
    final role = UserRole.fromApi(user['role']?.toString() ?? '');
    final rawName = user['full_name']?.toString().trim() ?? '';
    final permissions = PermissionScope.granted(
      user['permissions'] as List<dynamic>? ?? const [],
    );
    // A temporary password unlocks nothing but the password change
    // screen: business data is loaded only once it is changed.
    final mustChangePassword = user['must_change_password'] == true;
    final serverSiteName = user['site_name']?.toString().trim() ?? '';
    _userSession = _createSession(
      role, provider,
      customName: rawName.isNotEmpty ? rawName : email,
      customEmail: email,
      customPhone: user['phone']?.toString() ?? '',
      mustChangePassword: mustChangePassword,
    ).copyWith(
      id: user['id']?.toString(),
      permissions: permissions,
      siteName: serverSiteName.isNotEmpty ? serverSiteName : null,
    );
    if (!mustChangePassword) {
      await _loadRoleData(
        role: role, email: email,
        siteId: user['site_id']?.toString() ?? '', siteName: serverSiteName,
        unitId: user['unit_id']?.toString() ?? '',
        historicalUnit: user['unit_is_historical'] == true,
      );
    }
    return role;
  }

  /// Restores the last synchronized resident dashboard on native offline cold start.
  bool restoreOfflineResidentSession() {
    final cached = ResidentDashboardCache.readAuthorizedOfflineSession();
    if (cached == null) return false;
    _userSession = _createSession(
      cached.role,
      AuthProvider.local,
      customName: cached.fullName.isNotEmpty ? cached.fullName : cached.email,
      customEmail: cached.email,
    ).copyWith(
      id: cached.residentId,
      siteName: cached.siteName,
      unitName: cached.unitName,
    );
    _activeUnit = cached.toApartmentUnit();
    residentDashboardLoad.markAnswered(cached.unitId);
    _isOffline = true;
    _lastSyncTime = 'Çevrimdışı önbellekten yüklendi';
    _restoredFromOfflineCache = true;
    _isAuthenticated = true;
    _applySnapshot(cached.snapshot);
    _authMessage = null;
    notify();
    return true;
  }

  Future<bool> loginWithPassword(
    String email,
    String password, {
    UserRole? targetRole,
    SiteAdminActivePath? adminPath,
  }) async {
    if (email.trim().isEmpty || password.trim().isEmpty) {
      _authMessage = 'E-posta ve şifre zorunludur.';
      notify();
      return false;
    }

    final trimmedEmail = email.trim();
    final trimmedPass = password.trim();

    // 1. Try remote authentication if not test mode
    if (!isTestMode) {
      try {
        final url = ApiClient.uri('/api/v1/auth/login');
        final response = await ApiClient.post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: json.encode({
            'email': trimmedEmail,
            'password': trimmedPass,
          }),
        ).timeout(const Duration(seconds: 4));

        if (response.statusCode == 200) {
          final data = json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
          return await _applyServerAuthResponse(
            data,
            trimmedEmail,
            adminPath: adminPath,
            successMessagePrefix: 'Şifre ile başarıyla giriş yapıldı',
          );
        } else if (response.statusCode == 429) {
          _authMessage = AppStrings.localizedErrorMessage('HTTP_429');
          notify();
          return false;
        } else if (const [400, 401, 403, 503].contains(response.statusCode)) {
          final errorBody = utf8.decode(response.bodyBytes);
          _authMessage = isInvalidCredentialsBody(errorBody)
              ? 'Hatalı e-posta veya şifre. Lütfen girdiğiniz bilgileri kontrol edin.'
              : extractErrorMessage(response, fallback: 'E-posta veya şifre hatalı.');
          notify();
          return false;
        } else {
          _authMessage = 'Giriş yapılamadı (Sunucu yanıt kodu: ${response.statusCode}).';
          notify();
          return false;
        }
      } catch (e) {
        ApiClient.clearSession();
        _isAuthenticated = false;
        debugPrint('loginWithPassword backend call error: $e');
        _authMessage = 'Sunucuya bağlanılamadı. Lütfen internet bağlantınızı kontrol edip tekrar deneyin.';
        notify();
        return false;
      }
    }

    // 2. Local / Test Mode / Offline resolution
    if (_provisionedCredentials != null && _provisionedCredentials!.adminEmail.toLowerCase() == trimmedEmail.toLowerCase()) {
      loginAsProvisionedSiteManager(adminPath: adminPath);
      return true;
    }

    if (_provisionedHomeOwner != null && _provisionedHomeOwner!.email.toLowerCase() == trimmedEmail.toLowerCase()) {
      loginAsProvisionedHomeOwner();
      return true;
    }

    final matchedSite = findSiteByAdminEmail(_saasSites, trimmedEmail);
    if (matchedSite != null) {
      loginAsSiteManager(matchedSite, adminPath: adminPath);
      return true;
    }

    final matchedHo = findHomeOwnerByEmail(_homeOwners, trimmedEmail);
    if (matchedHo != null) {
      loginAsHomeOwner(matchedHo);
      return true;
    }

    final role = targetRole ?? inferRoleFromEmail(trimmedEmail);

    if (adminPath != null) {
      _siteAdminPath = adminPath;
    }

    if (role == UserRole.saasAdmin) {
      loadSaasSites();
    } else if (role == UserRole.siteManager) {
      attachCurrentManagedSiteForUser(email: trimmedEmail);
      fetchSiteManagerOverview(siteId: _currentManagedSite?.id, period: _selectedDuesMonth);
    } else {
      attachActiveUnitForUser(email: trimmedEmail);
    }

    _userSession = _createSession(role, AuthProvider.local, customEmail: trimmedEmail);
    _isAuthenticated = true;
    _authMessage = 'Şifre ile başarıyla giriş yapıldı (${role.displayName}).';
    notify();
    return true;
  }

  Future<void> loginWithGoogle() async {
    if (!isTestMode) {
      try {
        await prepareGoogleSignIn();
        final account = await GoogleSignIn.instance.authenticate();
        await _completeGoogleSignIn(account);
      } catch (_) {
        _authMessage = DashboardController._googleClientId.isEmpty
            ? 'Google ile giriş yapılandırılmamış. GOOGLE_CLIENT_ID ayarını ekleyin.'
            : 'Google hesabıyla giriş başlatılamadı. Tekrar deneyin.';
        notify();
      }
      return;
    }
    const role = UserRole.homeOwner;
    _userSession = _createSession(
      role,
      AuthProvider.google,
      customName: 'Google Kullanıcısı',
      customEmail: 'user@gmail.com',
      avatarUrl: 'https://lh3.googleusercontent.com/a/google-user-icon',
    );
    _isAuthenticated = true;
    _authMessage = 'Google hesabı ile tek tıkla giriş sağlandı.';
    notify();
  }

  Future<bool> registerNewSite({
    required String name,
    required String city,
    required String address,
    required String adminName,
    required String adminEmail,
    required String adminPhone,
    String planType = 'STANDARD',
    List<String>? blocks,
  }) async {
    _lastSiteRegistrationError = null;
    final siteBlocks = blocks ?? const <String>[];
    // The placeholder is for the offline test mode only; live responses must carry the password.
    final tempPassword = 'SP-${DateTime.now().millisecondsSinceEpoch.toString().substring(9)}-PASS';

    if (!isTestMode) {
      try {
        final url = ApiClient.uri('/api/v1/saas/sites');
        final response = await ApiClient.post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: json.encode({
            'site_name': name,
            'city': city,
            'address': address,
            'site_admin_full_name': adminName,
            'site_admin_email': adminEmail,
            'site_admin_phone': adminPhone,
            'plan_type': planType,
            'blocks': siteBlocks,
          }),
        ).timeout(const Duration(seconds: 5));

        if (response.statusCode == 200 || response.statusCode == 201) {
          final data = json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
          final createdSiteId = (data['site_id'] ?? data['id'])?.toString() ?? '${_saasSites.length + 1}';
          final createdPassword = data['temporary_password']?.toString();
          if (createdPassword == null || createdPassword.isEmpty) {
            _lastSiteRegistrationError = 'Sunucu geçici şifre döndürmedi.';
            AppLogger.warn('Site registration response had no temporary password', tag: 'Sites');
            notify();
            return false;
          }
          final newSite = TenantSiteItem(
            id: createdSiteId,
            name: name,
            city: city,
            address: address,
            status: 'ACTIVE',
            planType: planType,
            totalUnits: 0,
            monthlyCollectionVolume: Decimal.zero,
            adminName: adminName,
            adminEmail: adminEmail,
            adminPhone: adminPhone,
            actionCount: 0,
            blocks: siteBlocks,
          );
          _saasSites = [newSite, ..._saasSites.where((s) => s.id != createdSiteId)];
          _managedSitesList = List.from(_saasSites);
          _provisionedCredentials = ProvisionedSiteCredentials(
            siteId: createdSiteId,
            siteName: name,
            adminName: adminName,
            adminEmail: adminEmail,
            temporaryPassword: createdPassword,
            planType: planType,
            temporaryPasswordExpiresAt: DateTime.tryParse('${data['temporary_password_expires_at']}'),
          );
          _authMessage = '$name başarıyla kaydedildi.';
          notify();
          return true;
        } else {
          _lastSiteRegistrationError = extractErrorMessage(response, fallback: 'Site kaydı başarısız oldu (HTTP ${response.statusCode})');
          authSessionStore.lastSiteRegistrationErrorCode = emailTakenCode(utf8.decode(response.bodyBytes));
          AppLogger.warn('Site registration was refused', tag: 'Sites', context: {'status_code': response.statusCode});
          notify();
          return false;
        }
      } catch (e) {
        AppLogger.warn('Site registration did not reach the server', tag: 'Sites');
        _lastSiteRegistrationError = 'Bağlantı hatası: Sunucuya ulaşılamadı.';
        notify();
        return false;
      }
    }

    int maxSiteId = 0;
    for (final s in _saasSites) {
      final parsed = int.tryParse(s.id);
      if (parsed != null && parsed > maxSiteId) {
        maxSiteId = parsed;
      }
    }
    final simulatedSiteId = '${maxSiteId > 0 ? maxSiteId + 1 : _saasSites.length + 1}';

    final newSite = TenantSiteItem(
      id: simulatedSiteId,
      name: name,
      city: city,
      address: address,
      status: 'ACTIVE',
      planType: planType,
      totalUnits: 0,
      monthlyCollectionVolume: Decimal.zero,
      adminName: adminName,
      adminEmail: adminEmail,
      adminPhone: adminPhone,
      actionCount: 0,
      blocks: siteBlocks,
    );

    _saasSites = [newSite, ..._saasSites];
    _managedSitesList = List.from(_saasSites);
    _provisionedCredentials = ProvisionedSiteCredentials(
      siteId: simulatedSiteId,
      siteName: name,
      adminName: adminName,
      adminEmail: adminEmail,
      temporaryPassword: tempPassword,
      planType: planType,
    );
    _authMessage = '$name başarıyla kaydedildi.';
    notify();
    return true;
  }

  /// Invariant Guard: Check if a site can be deleted.
  /// Allowed if and only if hasActions is false.
  bool canDeleteSite(String siteId) {
    for (final s in _saasSites) {
      if (s.id == siteId) return !s.hasActions;
    }
    return false;
  }

  /// Deletes a site if there are no related actions (units, dues, transactions).
  /// Strictly rejects deletion if site has active entities or records.
  bool deleteSite(String siteId) {
    final index = _saasSites.indexWhere((s) => s.id == siteId);
    if (index == -1) return false;
    final site = _saasSites[index];
    if (site.hasActions) {
      _authMessage = '${site.name} sitesine ait aktif hareketler bulunduğundan silinemez.';
      notify();
      return false;
    }
    _saasSites.removeAt(index);
    _authMessage = '${site.name} başarıyla silindi.';
    notify();

    if (!isTestMode) {
      final url = ApiClient.uri('/api/v1/saas/sites/$siteId');
      unawaited(
        // The platform KPI banner is server computed, so refresh it once the delete lands.
        ApiClient.delete(url).then<void>(
          (_) => fetchSaasStats(),
          onError: (Object error) {
            debugPrint('deleteSite remote sync notice: $error');
          },
        ),
      );
    }

    return true;
  }

  /// The server's reason for refusing the last site edit, shown in the form.
  String? get lastSiteUpdateError => _lastSiteUpdateError;

  /// Updates existing site information and manager details.
  Future<bool> updateSite({
    required String siteId,
    String? name,
    String? city,
    String? address,
    String? status,
    String? planType,
    String? adminName,
    String? adminEmail,
    String? adminPhone,
    List<String>? blocks,
  }) async {
    _lastSiteUpdateError = null;
    final index = _saasSites.indexWhere((s) => s.id == siteId);
    if (index == -1) return false;
    final currentSite = _saasSites[index];

    final updatedSite = currentSite.copyWith(
      name: name ?? currentSite.name,
      city: city ?? currentSite.city,
      address: address ?? currentSite.address,
      status: status ?? currentSite.status,
      planType: planType ?? currentSite.planType,
      adminName: adminName ?? currentSite.adminName,
      adminEmail: adminEmail ?? currentSite.adminEmail,
      adminPhone: adminPhone ?? currentSite.adminPhone,
      blocks: blocks ?? currentSite.blocks,
    );

    _saasSites[index] = updatedSite;
    if (_currentManagedSite?.id == siteId) {
      _currentManagedSite = updatedSite;
    }
    final savedMessage = '${updatedSite.name} bilgileri başarıyla güncellendi.';
    if (isTestMode) _authMessage = savedMessage;
    notify();

    if (!isTestMode) {
      try {
        final url = ApiClient.uri('/api/v1/saas/sites/$siteId');
        final payload = <String, dynamic>{};
        if (name != null) payload['site_name'] = name;
        if (city != null) payload['city'] = city;
        if (address != null) payload['address'] = address;
        if (status != null) payload['status'] = status;
        if (planType != null) payload['plan_type'] = planType;
        if (adminName != null) payload['site_admin_full_name'] = adminName;
        if (adminEmail != null) payload['site_admin_email'] = adminEmail;
        if (adminPhone != null) payload['site_admin_phone'] = adminPhone;
        if (blocks != null) payload['blocks'] = blocks;

        final response = await ApiClient.put(
          url,
          headers: {'Content-Type': 'application/json'},
          body: json.encode(payload),
        );

        if (response.statusCode == 200) {
          final data = json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
          final freshBlocks = (data['blocks'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? updatedSite.blocks;
          _saasSites[index] = updatedSite.copyWith(
            name: data['site_name']?.toString() ?? updatedSite.name,
            city: data['city']?.toString() ?? updatedSite.city,
            address: data['address']?.toString() ?? updatedSite.address,
            status: data['status']?.toString() ?? updatedSite.status,
            planType: data['plan_type']?.toString() ?? updatedSite.planType,
            adminName: data['primary_manager_name']?.toString() ?? updatedSite.adminName,
            adminEmail: data['primary_manager_email']?.toString() ?? updatedSite.adminEmail,
            adminPhone: data['primary_manager_phone']?.toString() ?? updatedSite.adminPhone,
            blocks: freshBlocks,
          );
          if (_currentManagedSite?.id == siteId) {
            _currentManagedSite = _saasSites[index];
          }
          _authMessage = savedMessage;
          notify();
          return true;
        }
        AppLogger.warn('updateSite failed with status: ${response.statusCode}');
        _rollBackSiteUpdate(index, currentSite, extractErrorMessage(response));
        return false;
      } catch (e) {
        AppLogger.warn('updateSite remote sync error: $e');
        _rollBackSiteUpdate(index, currentSite, null);
        return false;
      }
    }

    return true;
  }

  /// Restores the card after the server rejected an edit, so the screen never
  /// shows values that were not stored.
  void _rollBackSiteUpdate(int index, TenantSiteItem previous, String? reason) {
    if (index < _saasSites.length && _saasSites[index].id == previous.id) {
      _saasSites[index] = previous;
    }
    if (_currentManagedSite?.id == previous.id) {
      _currentManagedSite = previous;
    }
    _lastSiteUpdateError = reason;
    final detail = (reason == null || reason.isEmpty) ? '' : ' ($reason)';
    _authMessage = '${previous.name} bilgileri kaydedilemedi$detail.';
    notify();
  }

  /// Generates/renews a temporary management password for a site manager.
  /// Sets mustChangePassword and triggers credentials presentation dialog.
  Future<bool> resetSiteManagerPassword(String siteId) async {
    final index = _saasSites.indexWhere((s) => s.id == siteId);
    if (index == -1) return false;
    final site = _saasSites[index];

    String tempPassword = 'SP-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}-PASS';
    _siteAdminResetNeedsStepUp = false;
    DateTime? expiresAt;

    if (!isTestMode) {
      try {
        final url = ApiClient.uri('/api/v1/saas/sites/$siteId/reset-admin-password');
        final response = await ApiClient.post(url).timeout(const Duration(seconds: 5));
        if (response.statusCode == 200) {
          final data = json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
          final issued = data['temporary_password']?.toString();
          if (issued == null || issued.isEmpty) {
            _authMessage = 'Sunucu geçici şifre döndürmedi.';
            notify();
            return false;
          }
          tempPassword = issued;
          expiresAt = DateTime.tryParse('${data['temporary_password_expires_at']}');
          await fetchSaasSites(); // Refreshes the card's status and expiry.
        } else {
          _siteAdminResetNeedsStepUp = isStepUpRequired(() => ApiClient.decode(response));
          // The dialog asks for the password next; a failure message would show first.
          _authMessage = _siteAdminResetNeedsStepUp ? null : extractErrorMessage(
            response,
            fallback: 'Şifre yenilenemedi.',
          );
          notify();
          return false;
        }
      } catch (e) {
        debugPrint('resetSiteManagerPassword remote sync error: $e');
        _authMessage = 'Bağlantı hatası: Şifre yenilenemedi.';
        notify();
        return false;
      }
    }

    _provisionedCredentials = ProvisionedSiteCredentials(
      siteId: site.id,
      siteName: site.name,
      adminName: site.adminName,
      adminEmail: site.adminEmail,
      temporaryPassword: tempPassword,
      planType: site.planType,
      isRenewal: true,
      temporaryPasswordExpiresAt: expiresAt,
    );
    _authMessage = '${site.name} yöneticisi için yeni geçici şifre üretildi.';
    notify();
    return true;
  }

  Future<bool> changePassword({
    required String email,
    required String currentPassword,
    required String newPassword,
  }) async {
    passwordChangeError = null;
    if (email.trim().isEmpty || currentPassword.trim().isEmpty || newPassword.trim().isEmpty) {
      _authMessage = 'Lütfen tüm şifre alanlarını eksiksiz doldurunuz.';
      passwordChangeError = authMessage;
      notify();
      return false;
    }

    if (newPassword.trim().length < 10) {
      _authMessage = 'Yeni şifre en az 10 karakter olmalıdır.';
      passwordChangeError = authMessage;
      notify();
      return false;
    }

    if (!isTestMode) {
      try {
        final url = ApiClient.uri('/api/v1/auth/change-password');
        final response = await ApiClient.post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: json.encode({
            'email': email.trim().toLowerCase(),
            'current_password': currentPassword.trim(),
            'new_password': newPassword.trim(),
          }),
        ).timeout(const Duration(seconds: 5));

        if (response.statusCode == 200) {
          final data = json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
          ApiClient.setSession(data);
          final userData = data['user'] as Map<String, dynamic>? ?? const {};
          await _loadRoleData(
            role: _userSession.role,
            email: _userSession.email,
            siteId: userData['site_id']?.toString() ?? '',
            unitId: userData['unit_id']?.toString() ?? '',
            historicalUnit: userData['unit_is_historical'] == true,
          );
          // Cleared last: the router leaves the password change screen only
          // once the role's data is in place, so the home page never opens empty.
          _userSession = _userSession.copyWith(mustChangePassword: false);
          _authMessage = 'Şifreniz başarıyla güncellendi.';
          notify();
          return true;
        } else {
          _authMessage = extractErrorMessage(
            response,
            fallback: 'Şifre değiştirilemedi.',
          );
          passwordChangeError = authMessage;
          notify();
          return false;
        }
      } catch (e) {
        debugPrint('changePassword error: $e');
        _authMessage = 'Bağlantı hatası: Şifre değiştirilemedi.';
        passwordChangeError = authMessage;
        notify();
        return false;
      }
    }

    _userSession = _userSession.copyWith(mustChangePassword: false);
    _authMessage = 'Şifreniz başarıyla güncellendi (Test Modu).';
    notify();
    return true;
  }

  /// Loads what the role's home page shows right after sign-in.
  Future<void> _loadRoleData({
    required UserRole role,
    required String email,
    required String siteId,
    String siteName = '',
    required String unitId,
    bool historicalUnit = false,
  }) async {
    // Role-scoped fetches (canReadSiteDirectory, canManageHousehold) read the
    // session role, so it must be the signed-in user's before anything loads.
    _userSession = _userSession.copyWith(role: role);
    switch (role) {
      case UserRole.saasAdmin:
        await fetchSaasSites();
      case UserRole.siteManager:
        attachCurrentManagedSiteForUser(email: email, siteId: siteId);
        await fetchSiteManagerOverview(
          siteId: siteId.isNotEmpty ? siteId : _currentManagedSite?.id,
          period: _selectedDuesMonth,
        );
      case UserRole.homeOwner:
      case UserRole.homeResident:
      case UserRole.auditor:
        // An empty server result means no current unit or outstanding historical liability.
        if (unitId.isNotEmpty || isTestMode) {
          attachActiveUnitForUser(email: email, siteId: siteId, siteName: siteName, unitId: unitId, fetchDashboard: false);
        } else {
          _activeUnit = ApartmentUnit.empty;
        }
        if (_activeUnit.id.isNotEmpty) {
          if (historicalUnit) {
            await fetchResidentHistoricalDashboard();
          } else {
            await fetchResidentDashboard(_activeUnit.id);
          }
        }
        final audited = role == UserRole.auditor && !isTestMode ? await auditedSiteName(siteId) : null;
        if (audited != null) _userSession = _userSession.copyWith(siteName: audited);
      case UserRole.accountant:
        break; // The board loads its own rows across the assigned sites.
    }
  }

  void clearProvisionedCredentials() {
    _provisionedCredentials = null;
    notify();
  }


  void clearAuthMessage() {
    _authMessage = null;
    notify();
  }

  void setAuthError(String message) {
    _authMessage = message;
    notify();
  }

  // Bank Statement Ingestion & Automated Reconciliation Methods (STORY-07-02)


  UserSession _createSession(
    UserRole role,
    AuthProvider provider, {
    String? customName,
    String? customEmail,
    String? customPhone,
    String? avatarUrl,
    bool mustChangePassword = false,
  }) {
    final permissions = permissionScopesFor(role);

    final name = customName ?? role.displayName;
    final email = customEmail ?? (role == UserRole.saasAdmin ? 'admin@sitepulse.local' : '');
    final phone = customPhone ?? '';

    final resolvedSiteName = (role == UserRole.siteManager && _currentManagedSite != null && _currentManagedSite!.name.isNotEmpty)
        ? _currentManagedSite!.name
        : (_activeUnit.siteName.isNotEmpty
            ? _activeUnit.siteName
            : (_saasSites.isNotEmpty ? _saasSites.first.name : ''));

    return UserSession(
      id: 'usr-${role.name}',
      fullName: name,
      email: email,
      phone: phone,
      role: role,
      siteName: resolvedSiteName,
      unitName: (role == UserRole.homeOwner || role == UserRole.homeResident)
          ? (_activeUnit.displayLabel.isNotEmpty ? _activeUnit.displayLabel : 'Bağımsız Bölüm')
          : (role == UserRole.accountant ? 'Görevli olduğunuz site' : 'Tüm Kompleks'),
      authProvider: provider,
      avatarUrl: avatarUrl,
      permissions: permissions,
      mustChangePassword: mustChangePassword,
    );
  }


}
