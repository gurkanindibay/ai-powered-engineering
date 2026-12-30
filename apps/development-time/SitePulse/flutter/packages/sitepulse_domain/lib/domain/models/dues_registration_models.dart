part of 'dues_models.dart';

class UnitResidentMember {
  final String id;
  final String fullName;
  final String relationship;
  final String phone;
  final String email;
  final bool isOwner;
  final String permissionScope;

  /// Person card of the member, when the server knows it.
  final int? personId;

  const UnitResidentMember({
    this.personId,
    required this.id,
    required this.fullName,
    required this.relationship,
    this.phone = '',
    this.email = '',
    this.isOwner = false,
    this.permissionScope = 'Sakin Yetkisi',
  });

  String get residentId => id;

  UnitResidentMember copyWith({
    String? fullName,
    String? phone,
    String? email,
  }) => UnitResidentMember(
    id: id,
    fullName: fullName ?? this.fullName,
    relationship: relationship,
    phone: phone ?? this.phone,
    email: email ?? this.email,
    isOwner: isOwner,
    permissionScope: permissionScope,
    personId: personId,
  );

  factory UnitResidentMember.fromJson(Map<String, dynamic> json) {
    return UnitResidentMember(
      personId: (json['person_id'] as num?)?.toInt(),
      id: json['resident_id']?.toString() ?? json['id']?.toString() ?? '',
      fullName:
          json['full_name']?.toString() ?? json['fullName']?.toString() ?? '',
      relationship: json['relationship']?.toString() ?? 'Ev Sakini',
      phone: json['phone']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      isOwner: json['is_owner'] as bool? ?? json['isOwner'] as bool? ?? false,
      permissionScope:
          json['permission_scope']?.toString() ??
          json['permissionScope']?.toString() ??
          'Sakin Yetkisi',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'resident_id': id,
      if (personId != null) 'person_id': personId,
      'full_name': fullName,
      'relationship': relationship,
      'phone': phone,
      'email': email,
      'is_owner': isOwner,
      'permission_scope': permissionScope,
    };
  }
}

/// One site announcement as the server returns it for residents.
class SiteAnnouncement {
  final String id;
  final String title;
  final String body;
  final DateTime? createdAt;

  /// Set when the manager changed it after publishing.
  final DateTime? editedAt;

  const SiteAnnouncement({
    required this.id,
    required this.title,
    required this.body,
    this.createdAt,
    this.editedAt,
  });

  factory SiteAnnouncement.fromJson(Map<String, dynamic> json) =>
      SiteAnnouncement(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        body: json['body']?.toString() ?? '',
        createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '')
            ?.toLocal(),
        editedAt: DateTime.tryParse(json['edited_at']?.toString() ?? '')
            ?.toLocal(),
      );
}

class UnitInviteInfo {
  final String inviteUrl;
  final String token;
  final String unitLabel;
  final String expiresAtStr;
  final String securityNotice;
  final String title;

  final String siteName;

  const UnitInviteInfo({
    required this.inviteUrl,
    required this.token,
    required this.unitLabel,
    required this.expiresAtStr,
    required this.securityNotice,
    this.title = 'Hane Sakini Davet Linki',
    this.siteName = '',
  });
}

class RegistrationRequestItem {
  final String id;
  final String block;
  final int unitNo;
  final int floor;
  final String fullName;
  final String email;
  final String phone;
  final bool isResident;
  final Decimal duesAmount;
  final String timeAgoStr;

  const RegistrationRequestItem({
    required this.id,
    required this.block,
    required this.unitNo,
    required this.floor,
    required this.fullName,
    required this.email,
    required this.phone,
    required this.isResident,
    required this.duesAmount,
    required this.timeAgoStr,
  });

  String get flatDesc => unitLabel(block, unitNo);
}

/// A decided (approved or rejected) self-registration request.
class RegistrationDecisionItem {
  final String id;
  final String block;
  final int unitNo;
  final String fullName;
  final bool isResident;
  final bool approved;
  final DateTime? decidedAt;
  final String? decidedByName;
  final String? rejectionReason;

  const RegistrationDecisionItem({
    required this.id,
    required this.block,
    required this.unitNo,
    required this.fullName,
    required this.isResident,
    required this.approved,
    this.decidedAt,
    this.decidedByName,
    this.rejectionReason,
  });

  String get flatDesc => unitLabel(block, unitNo);
}

class ProvisionedSiteCredentials {
  final String siteId;
  final String siteName;
  final String adminName;
  final String adminEmail;
  final String temporaryPassword;
  final String planType;
  final bool isRenewal;
  final DateTime? temporaryPasswordExpiresAt;

  const ProvisionedSiteCredentials({
    required this.siteId,
    required this.siteName,
    required this.adminName,
    required this.adminEmail,
    required this.temporaryPassword,
    required this.planType,
    this.isRenewal = false,
    this.temporaryPasswordExpiresAt,
  });
}

/// A home owner the manager just registered. The person activates the account
/// through their own link; no password ever reaches the manager.
class ProvisionedHomeOwnerCredentials {
  final String block;
  final int unitNo;
  final String ownerName;
  final String email;
  final String phone;

  /// `SENT`, `DELIVERY_FAILED`, `NO_EMAIL`, or `null` when unknown.
  final String? activationStatus;

  /// Configuration gaps or defaults (`DUES_TARIFF_MISSING`, `LAND_SHARE_DEFAULTED`).
  final List<String> warnings;
  final bool isResident;
  /// Zero may be explicit or mean no tariff; check [warnings] for
  /// `DUES_TARIFF_MISSING` before treating it as a configured amount.
  final Decimal duesAmount;
  final String? houseType;

  const ProvisionedHomeOwnerCredentials({
    required this.block,
    required this.unitNo,
    required this.ownerName,
    required this.email,
    required this.phone,
    this.activationStatus,
    this.warnings = const [],
    required this.isResident,
    required this.duesAmount,
    this.houseType,
  });
}
