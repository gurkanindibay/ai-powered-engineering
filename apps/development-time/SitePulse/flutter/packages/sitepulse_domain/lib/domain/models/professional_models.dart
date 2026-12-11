import 'auth_models.dart';

/// A signed data processing agreement between a site and an accountant (RL-4).
class DataAgreement {
  const DataAgreement({required this.signedOn, required this.reference});

  factory DataAgreement.fromJson(Map<String, dynamic> json) => DataAgreement(
    signedOn: DateTime.parse(json['signed_on'] as String),
    reference: json['reference'] as String,
  );

  final DateTime signedOn;
  final String reference;

  Map<String, dynamic> toJson() => {
    'signed_on': signedOn.toIso8601String().substring(0, 10),
    'reference': reference,
  };
}

/// One accountant or auditor of a site.
class ProfessionalAccount {
  const ProfessionalAccount({
    required this.userId,
    required this.fullName,
    required this.email,
    required this.role,
    required this.activated,
    required this.hasAccess,
    this.agreement,
  });

  factory ProfessionalAccount.fromJson(Map<String, dynamic> json) =>
      ProfessionalAccount(
        userId: json['user_id'] as String,
        fullName: json['full_name'] as String,
        email: json['email'] as String,
        role: UserRole.fromApi(json['role']),
        activated: json['activated'] as bool,
        hasAccess: json['has_access'] as bool,
        agreement: json['agreement'] == null
            ? null
            : DataAgreement.fromJson(json['agreement'] as Map<String, dynamic>),
      );

  final String userId;
  final String fullName;
  final String email;
  final UserRole role;
  final bool activated;

  /// False for an accountant whose agreement is not recorded.
  final bool hasAccess;
  final DataAgreement? agreement;
}

/// A (site, role) pair the signed-in account can act as.
class AccountProfile {
  const AccountProfile({
    required this.siteId,
    required this.siteName,
    required this.role,
    required this.active,
  });

  factory AccountProfile.fromJson(Map<String, dynamic> json) => AccountProfile(
    siteId: json['site_id'] as String,
    siteName: json['site_name'] as String,
    role: UserRole.fromApi(json['role']),
    active: json['active'] as bool,
  );

  final String siteId;
  final String siteName;
  final UserRole role;
  final bool active;
}
