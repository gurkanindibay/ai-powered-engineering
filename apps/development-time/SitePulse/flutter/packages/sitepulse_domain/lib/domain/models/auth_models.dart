enum UserRole {
  homeOwner('Kat Maliki (Ev Sahibi)', 'AY'),
  homeResident('Ev Sakini (Aile / Kiracı)', 'ZY'),
  siteManager('Site Yöneticisi', 'MD'),
  saasAdmin('Platform Yöneticisi', 'SA'),
  /// Denetçi (KMK 41): read-only books and large-expense approval (SPEC-009).
  auditor('Denetçi', 'DN'),
  /// Muhasebeci: closes months and years on several assigned sites (RL-1).
  accountant('Muhasebeci', 'MH');

  static UserRole fromApi(Object? value) => switch (value) {
    'HOME_OWNER' => UserRole.homeOwner,
    'HOME_RESIDENT' => UserRole.homeResident,
    'SITE_MANAGER' => UserRole.siteManager,
    'SAAS_ADMIN' => UserRole.saasAdmin,
    'AUDITOR' => UserRole.auditor,
    'ACCOUNTANT' => UserRole.accountant,
    _ => throw const FormatException('Unknown server role'),
  };

  final String displayName;
  final String initials;
  const UserRole(this.displayName, this.initials);
}

enum SiteAdminActivePath {
  managerCockpit(
    'Site Yönetim Paneli',
    'Tüm bloklar, aidat tahsilat tablosu ve sakin onayları',
  ),
  myFlatOwner(
    'Kendi Dairem (Kat Maliki)',
    'B Blok D:1 yönetici dairesi aidat, makbuz ve hane yönetimi',
  );

  final String title;
  final String description;
  const SiteAdminActivePath(this.title, this.description);
}

enum AuthProvider {
  local('Şifre ile Giriş', '🔑'),
  google('Google Hesabı', '🌐'),
  hybrid('Şifre & Google', '⚡');

  final String label;
  final String iconLabel;
  const AuthProvider(this.label, this.iconLabel);

  /// Parses an API `auth_provider` string, returning `null` when unrecognized.
  static AuthProvider? tryFromApi(Object? raw) {
    return switch (raw?.toString().toUpperCase()) {
      'GOOGLE' => AuthProvider.google,
      'HYBRID' => AuthProvider.hybrid,
      'LOCAL' => AuthProvider.local,
      _ => null,
    };
  }
}

class PermissionScope {
  final String code;
  final bool isGranted;

  const PermissionScope({required this.code, this.isGranted = true});

  /// The server sends only the codes the user holds. An entry that is not a
  /// string grants nothing, so it is skipped instead of failing the sign-in.
  static List<PermissionScope> granted(Iterable<Object?> codes) => [
    for (final code in codes.whereType<String>()) PermissionScope(code: code),
  ];
}

class UserSession {
  final String id;
  final String fullName;
  final String email;
  final String phone;
  final UserRole role;
  final String siteName;
  final String unitName;
  final AuthProvider authProvider;
  final String? avatarUrl;
  final List<PermissionScope> permissions;
  final bool mustChangePassword;

  const UserSession({
    required this.id,
    required this.fullName,
    required this.email,
    required this.phone,
    required this.role,
    required this.siteName,
    required this.unitName,
    required this.authProvider,
    this.avatarUrl,
    required this.permissions,
    this.mustChangePassword = false,
  });

  bool hasPermission(String code) =>
      permissions.any((p) => p.code == code && p.isGranted);

  UserSession copyWith({
    String? id,
    String? fullName,
    String? email,
    String? phone,
    UserRole? role,
    String? siteName,
    String? unitName,
    AuthProvider? authProvider,
    String? avatarUrl,
    List<PermissionScope>? permissions,
    bool? mustChangePassword,
  }) {
    return UserSession(
      id: id ?? this.id,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      siteName: siteName ?? this.siteName,
      unitName: unitName ?? this.unitName,
      authProvider: authProvider ?? this.authProvider,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      permissions: permissions ?? this.permissions,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
    );
  }
}

/// Account entry returned by `/api/v1/dev/users` for dev quick-login.
class DevQuickUser {
  final String email;
  final String fullName;
  final UserRole role;
  final String siteId;
  final String siteName;

  const DevQuickUser({
    required this.email,
    required this.fullName,
    required this.role,
    required this.siteId,
    required this.siteName,
  });

  factory DevQuickUser.fromJson(Map<String, dynamic> json) {
    return DevQuickUser(
      email: json['email']?.toString() ?? '',
      fullName: json['full_name']?.toString() ?? '',
      role: UserRole.fromApi(json['role']?.toString()),
      siteId: json['site_id']?.toString() ?? '',
      siteName: json['site_name']?.toString() ?? '',
    );
  }
}
