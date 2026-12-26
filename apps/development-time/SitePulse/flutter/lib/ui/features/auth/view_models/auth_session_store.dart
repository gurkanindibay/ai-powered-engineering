import 'package:flutter/foundation.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// Owns the authenticated session and short lived authentication feedback.
class AuthSessionStore extends ChangeNotifier {
  bool _isAuthenticated = false;
  bool get isAuthenticated => _isAuthenticated;
  set isAuthenticated(bool value) {
    if (_isAuthenticated == value) return;
    _isAuthenticated = value;
    // A new sign-in supersedes why the previous session ended.
    if (value) _sessionNotice = null;
    notifyListeners();
  }

  /// Why the sign-in screen is showing after a session ended; null otherwise.
  String? _sessionNotice;
  String? get sessionNotice => _sessionNotice;
  set sessionNotice(String? value) {
    if (_sessionNotice == value) return;
    _sessionNotice = value;
    notifyListeners();
  }

  UserSession _userSession = const UserSession(
    id: 'usr-homeOwner',
    fullName: 'Kat Maliki',
    email: '',
    phone: '',
    role: UserRole.homeOwner,
    siteName: '',
    unitName: 'Bağımsız Bölüm',
    authProvider: AuthProvider.local,
    permissions: [],
  );
  UserSession get userSession => _userSession;
  set userSession(UserSession value) {
    _userSession = value;
    notifyListeners();
  }

  String? _authMessage;
  String? get authMessage => _authMessage;
  set authMessage(String? value) {
    if (_authMessage == value) return;
    _authMessage = value;
    notifyListeners();
  }

  /// Set with [lastSiteRegistrationError] when the refusal has a known code.
  String? lastSiteRegistrationErrorCode;

  String? _lastSiteRegistrationError;
  String? get lastSiteRegistrationError => _lastSiteRegistrationError;
  set lastSiteRegistrationError(String? value) {
    lastSiteRegistrationErrorCode = null;
    if (_lastSiteRegistrationError == value) return;
    _lastSiteRegistrationError = value;
    notifyListeners();
  }

  ProvisionedSiteCredentials? _provisionedCredentials;
  ProvisionedSiteCredentials? get provisionedCredentials =>
      _provisionedCredentials;
  set provisionedCredentials(ProvisionedSiteCredentials? value) {
    _provisionedCredentials = value;
    notifyListeners();
  }

  ProvisionedHomeOwnerCredentials? _provisionedHomeOwner;
  ProvisionedHomeOwnerCredentials? get provisionedHomeOwner =>
      _provisionedHomeOwner;
  set provisionedHomeOwner(ProvisionedHomeOwnerCredentials? value) {
    _provisionedHomeOwner = value;
    notifyListeners();
  }
}
