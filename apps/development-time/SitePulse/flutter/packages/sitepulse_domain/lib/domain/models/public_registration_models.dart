/// Occupancy role selected during site-level public self-registration.
enum RegistrationOccupancyRole {
  owner(false),
  resident(true);

  const RegistrationOccupancyRole(this.isResident);

  final bool isResident;
}

/// Parsed target from a public `/join/...` invitation link.
class PublicRegistrationRouteTarget {
  final String siteSlug;
  final String? unitId;
  final String token;
  final String? relationship;
  final bool isUnitPath;

  const PublicRegistrationRouteTarget({
    required this.siteSlug,
    this.unitId,
    required this.token,
    this.relationship,
    this.isUnitPath = false,
  });

  /// True when the link targets unit-scoped co-resident registration.
  bool get isUnitInvite => isUnitPath;

  /// True when the URL contains the required path segments for its invite kind.
  bool get hasValidLinkStructure =>
      siteSlug.isNotEmpty && (!isUnitPath || (unitId ?? '').isNotEmpty);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PublicRegistrationRouteTarget &&
          siteSlug == other.siteSlug &&
          unitId == other.unitId &&
          token == other.token &&
          relationship == other.relationship &&
          isUnitPath == other.isUnitPath;

  @override
  int get hashCode =>
      Object.hash(siteSlug, unitId, token, relationship, isUnitPath);

  /// Parses `/join/{slug}` and `/join/{slug}/units/{unitId}` links, including
  /// incomplete `/join` paths so the UI can show an explicit invalid-link state.
  static PublicRegistrationRouteTarget? tryParse(Uri uri) {
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty || parts.first != 'join') return null;

    final token = (uri.queryParameters['token'] ?? '').trim();
    final relationship = uri.queryParameters['relationship']?.trim();

    if (parts.length == 1) {
      return PublicRegistrationRouteTarget(siteSlug: '', token: token);
    }
    if (parts.length == 2) {
      return PublicRegistrationRouteTarget(siteSlug: parts[1], token: token);
    }
    if (parts.length == 3 && parts[2] == 'units') {
      return PublicRegistrationRouteTarget(
        siteSlug: parts[1],
        unitId: '',
        token: token,
        relationship: relationship,
        isUnitPath: true,
      );
    }
    if (parts.length == 4 && parts[2] == 'units') {
      return PublicRegistrationRouteTarget(
        siteSlug: parts[1],
        unitId: parts[3],
        token: token,
        relationship: relationship,
        isUnitPath: true,
      );
    }
    return PublicRegistrationRouteTarget(siteSlug: '', token: token);
  }
}

/// Names behind a live invitation link, from `POST /api/v1/public/invitations/check`.
class InvitationPreview {
  final String siteName;

  /// The invited flat ("A Blok D:14"); null for a site-wide invitation.
  final String? unitLabel;

  const InvitationPreview({required this.siteName, this.unitLabel});

  factory InvitationPreview.fromJson(Map<String, dynamic> json) =>
      InvitationPreview(
        siteName: json['site_name']?.toString() ?? '',
        unitLabel: json['unit_label']?.toString(),
      );
}

/// Request payload for `POST /api/v1/registration/submit/{slug}`.
class SiteSelfRegistrationRequest {
  final String siteSlug;
  final String token;
  final String block;
  final int unitNo;
  final int floor;
  final String fullName;
  final String email;
  final String phone;
  final bool isResident;

  const SiteSelfRegistrationRequest({
    required this.siteSlug,
    required this.token,
    required this.block,
    required this.unitNo,
    required this.floor,
    required this.fullName,
    required this.email,
    required this.phone,
    required this.isResident,
  });

  Map<String, dynamic> toJson() => {
    'block': block,
    'unit_no': unitNo,
    'floor': floor,
    'full_name': fullName,
    'email': email,
    'phone': phone,
    'is_resident': isResident,
    if (token.isNotEmpty) 'token': token,
  };
}

/// Response returned by `POST /api/v1/registration/submit/{slug}` (`201 Created`).
class PendingSelfRegistrationResult {
  final String requestId;
  final String siteId;
  final String block;
  final int unitNo;
  final int floor;
  final String fullName;
  final String email;
  final String phone;
  final bool isResident;
  final String status;
  final DateTime? submittedAt;

  const PendingSelfRegistrationResult({
    required this.requestId,
    required this.siteId,
    required this.block,
    required this.unitNo,
    required this.floor,
    required this.fullName,
    required this.email,
    required this.phone,
    required this.isResident,
    required this.status,
    this.submittedAt,
  });

  factory PendingSelfRegistrationResult.fromJson(Map<String, dynamic> json) {
    return PendingSelfRegistrationResult(
      requestId: json['request_id']?.toString() ?? '',
      siteId: json['site_id']?.toString() ?? '',
      block: json['block']?.toString() ?? '',
      unitNo: (json['unit_no'] as num?)?.toInt() ?? 0,
      floor: (json['floor'] as num?)?.toInt() ?? 0,
      fullName: json['full_name']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      isResident: json['is_resident'] as bool? ?? false,
      status: json['status']?.toString() ?? 'PENDING',
      submittedAt: DateTime.tryParse(json['submitted_at']?.toString() ?? ''),
    );
  }
}

/// Request payload for `POST /api/v1/home-residents/register`.
class UnitResidentRegistrationRequest {
  final String token;
  final String fullName;
  final String email;
  final String? phone;
  final String? relationship;

  const UnitResidentRegistrationRequest({
    required this.token,
    required this.fullName,
    required this.email,
    this.phone,
    this.relationship,
  });

  Map<String, dynamic> toJson() => {
    'token': token,
    'full_name': fullName,
    'email': email,
    if (phone != null && phone!.isNotEmpty) 'phone': phone,
    if (relationship != null && relationship!.isNotEmpty)
      'relationship': relationship,
  };
}

/// Response returned by `POST /api/v1/home-residents/register` (`201 Created`).
class UnitResidentRegistrationResult {
  final String residentId;
  final String fullName;
  final String email;
  final String? phone;
  final String unitId;
  final String role;
  final String temporaryPassword;
  final String permissionScope;
  final DateTime? createdAt;

  const UnitResidentRegistrationResult({
    required this.residentId,
    required this.fullName,
    required this.email,
    this.phone,
    required this.unitId,
    required this.role,
    required this.temporaryPassword,
    required this.permissionScope,
    this.createdAt,
  });

  factory UnitResidentRegistrationResult.fromJson(Map<String, dynamic> json) {
    return UnitResidentRegistrationResult(
      residentId: json['resident_id']?.toString() ?? '',
      fullName: json['full_name']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      phone: json['phone']?.toString(),
      unitId: json['unit_id']?.toString() ?? '',
      role: json['role']?.toString() ?? 'HOME_RESIDENT',
      temporaryPassword: json['temporary_password']?.toString() ?? '',
      permissionScope: json['permission_scope']?.toString() ?? '',
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
    );
  }
}
