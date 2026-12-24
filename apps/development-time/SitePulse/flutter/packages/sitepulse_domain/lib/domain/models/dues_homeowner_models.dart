part of 'dues_models.dart';

class HomeOwnerItem {
  final String unitId;
  final String siteId;
  final String block;
  final int unitNo;
  final int floor;
  final String ownerFullName;
  final String email;
  final String phone;
  final String landShare;
  final Decimal monthlyDues;
  final String? houseType;
  final bool isResident;

  /// Activation link status of a freshly created account (`SENT`, `DELIVERY_FAILED`, `NO_EMAIL`).
  final String? activationStatus;

  /// Defaults the server applied when the account was created.
  final List<String> warnings;
  final bool mustChangePassword;
  final DateTime createdAt;
  final String occupancyStatus;
  final String? tenantFullName;
  final String? tenantEmail;
  final String? tenantPhone;
  final String? virtualIban;
  final List<UnitResidentMember> householdResidents;
  final Decimal? _operationalDuesBalance;
  Decimal get operationalDuesBalance => _operationalDuesBalance ?? Decimal.zero;
  final Decimal? _capitalDuesBalance;
  Decimal get capitalDuesBalance => _capitalDuesBalance ?? Decimal.zero;

  /// Owner + tenant advance (avans) balance of the unit, from the backend.
  final Decimal? _advanceBalance;
  Decimal get advanceBalance => _advanceBalance ?? Decimal.zero;
  final String? primaryResponsibleName;
  final String? primaryResponsibleRole;
  final String? primaryResponsiblePhone;
  final String? primaryResponsibleEmail;
  final String? primaryResponsibleMemberId;

  /// Person cards of the owner and tenant on record (unit to person links).
  final int? ownerPersonId;
  final int? tenantPersonId;

  OccupancyStatus get occupancy => OccupancyStatus.fromCode(occupancyStatus);

  bool get isTenantOccupied =>
      occupancy == OccupancyStatus.tenantOccupied ||
      (tenantFullName != null && tenantFullName!.isNotEmpty);
  bool get isVacant => occupancy == OccupancyStatus.vacant;
  bool get isOwnerOccupied => occupancy == OccupancyStatus.ownerOccupied;

  String get activeResponsibleResidentName {
    if (primaryResponsibleName != null && primaryResponsibleName!.isNotEmpty) {
      return primaryResponsibleName!;
    }
    if (isTenantOccupied) {
      return tenantFullName ?? 'Kiracı';
    }
    if (isVacant) {
      // Nobody lives there, so the owner answers for the flat.
      return ownerFullName.isNotEmpty ? ownerFullName : 'Boş Daire';
    }
    return ownerFullName.isNotEmpty ? ownerFullName : 'Kat Maliki';
  }

  String get activeResponsibleRoleLabel {
    if (primaryResponsibleRole != null && primaryResponsibleRole!.isNotEmpty) {
      switch (primaryResponsibleRole) {
        case 'TENANT':
          return 'Kiracı (Aktif Sorumlu)';
        case 'OWNER':
          return 'Kat Maliki (Aktif Sorumlu)';
        case 'RESIDENT':
          return 'Hane Sakini (Aktif Sorumlu)';
        default:
          return primaryResponsibleRole!;
      }
    }
    if (isTenantOccupied) {
      return 'Kiracı (Aktif Sorumlu)';
    }
    if (isVacant && ownerFullName.isEmpty) {
      return 'Boş Daire';
    }
    return 'Kat Maliki (Aktif Sorumlu)';
  }

  String get activeResponsiblePhone {
    if (primaryResponsiblePhone != null) {
      return primaryResponsiblePhone!;
    }
    if (primaryResponsibleRole == 'OWNER') {
      return phone;
    }
    if (primaryResponsibleRole == 'TENANT') {
      return tenantPhone ?? phone;
    }
    if (tenantPhone != null && tenantPhone!.isNotEmpty) {
      return tenantPhone!;
    }
    return phone;
  }

  String get activeResponsibleEmail {
    if (primaryResponsibleEmail != null) {
      return primaryResponsibleEmail!;
    }
    if (primaryResponsibleRole == 'OWNER') {
      return email;
    }
    if (primaryResponsibleRole == 'TENANT') {
      return tenantEmail ?? email;
    }
    if (tenantEmail != null && tenantEmail!.isNotEmpty) {
      return tenantEmail!;
    }
    return email;
  }

  const HomeOwnerItem({
    required this.unitId,
    required this.siteId,
    required this.block,
    required this.unitNo,
    required this.floor,
    required this.ownerFullName,
    required this.email,
    required this.phone,
    required this.landShare,
    required this.monthlyDues,
    this.houseType,
    required this.isResident,
    this.activationStatus,
    this.warnings = const [],
    required this.mustChangePassword,
    required this.createdAt,
    this.occupancyStatus = 'OWNER_OCCUPIED',
    this.tenantFullName,
    this.tenantEmail,
    this.tenantPhone,
    this.virtualIban,
    this.householdResidents = const [],
    Decimal? operationalDuesBalance,
    Decimal? capitalDuesBalance,
    Decimal? advanceBalance,
    this.primaryResponsibleName,
    this.primaryResponsibleRole,
    this.primaryResponsiblePhone,
    this.primaryResponsibleEmail,
    this.primaryResponsibleMemberId,
    this.ownerPersonId,
    this.tenantPersonId,
  }) : _operationalDuesBalance = operationalDuesBalance,
       _capitalDuesBalance = capitalDuesBalance,
       _advanceBalance = advanceBalance;

  factory HomeOwnerItem.fromJson(Map<String, dynamic> json) {
    // Legacy compatibility shim for older backends or cached payloads that sent the placeholder string.
    final rawOwnerName = json['owner_full_name']?.toString() ?? '';
    final ownerFullName = rawOwnerName.trim() == 'Kat Maliki Tanımlanmamış'
        ? ''
        : rawOwnerName;
    return HomeOwnerItem(
      unitId: json['unit_id']?.toString() ?? '',
      siteId: json['site_id']?.toString() ?? '',
      block: json['block']?.toString() ?? '',
      unitNo: (json['unit_no'] as num?)?.toInt() ?? 0,
      floor: (json['floor'] as num?)?.toInt() ?? 1,
      ownerFullName: ownerFullName,
      email: json['email']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      landShare: json['land_share']?.toString() ?? '1/24',
      monthlyDues: readDecimal(json, 'monthly_dues'),
      houseType: json['house_type']?.toString(),
      isResident: json['is_resident'] as bool? ?? true,
      activationStatus: (json['activation'] is Map)
          ? (json['activation'] as Map)['status']?.toString()
          : null,
      warnings: (json['warnings'] is List)
          ? (json['warnings'] as List).map((w) => w.toString()).toList()
          : const [],
      mustChangePassword: json['must_change_password'] as bool? ?? false,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      occupancyStatus: json['occupancy_status']?.toString() ?? 'OWNER_OCCUPIED',
      tenantFullName: json['tenant_full_name']?.toString(),
      tenantEmail: json['tenant_email']?.toString(),
      tenantPhone: json['tenant_phone']?.toString(),
      virtualIban: json['virtual_iban']?.toString(),
      householdResidents:
          (json['household_residents'] as List<dynamic>?)
              ?.map(
                (m) => UnitResidentMember.fromJson(m as Map<String, dynamic>),
              )
              .toList() ??
          const [],
      operationalDuesBalance: readDecimal(json, 'operational_dues_balance'),
      capitalDuesBalance: readDecimal(json, 'capital_dues_balance'),
      advanceBalance: readDecimal(json, 'advance_balance'),
      primaryResponsibleName: json['primary_responsible_name']?.toString(),
      primaryResponsibleRole: json['primary_responsible_role']?.toString(),
      primaryResponsiblePhone: json['primary_responsible_phone']?.toString(),
      primaryResponsibleEmail: json['primary_responsible_email']?.toString(),
      primaryResponsibleMemberId: json['primary_responsible_member_id']
          ?.toString(),
      ownerPersonId: (json['owner_person_id'] as num?)?.toInt(),
      tenantPersonId: (json['tenant_person_id'] as num?)?.toInt(),
    );
  }

  HomeOwnerItem copyWith({
    String? unitId,
    String? siteId,
    String? block,
    int? unitNo,
    int? floor,
    String? ownerFullName,
    String? email,
    String? phone,
    String? landShare,
    Decimal? monthlyDues,
    String? houseType,
    bool? isResident,
    String? activationStatus,
    bool? mustChangePassword,
    DateTime? createdAt,
    String? occupancyStatus,
    String? tenantFullName,
    String? tenantEmail,
    String? tenantPhone,
    String? virtualIban,
    bool clearTenant = false,
    List<UnitResidentMember>? householdResidents,
    Decimal? operationalDuesBalance,
    Decimal? capitalDuesBalance,
    Decimal? advanceBalance,
    String? primaryResponsibleName,
    String? primaryResponsibleRole,
    String? primaryResponsiblePhone,
    String? primaryResponsibleEmail,
    String? primaryResponsibleMemberId,
    bool clearPrimaryResponsible = false,
    int? ownerPersonId,
    int? tenantPersonId,
  }) {
    return HomeOwnerItem(
      unitId: unitId ?? this.unitId,
      siteId: siteId ?? this.siteId,
      block: block ?? this.block,
      unitNo: unitNo ?? this.unitNo,
      floor: floor ?? this.floor,
      ownerFullName: ownerFullName ?? this.ownerFullName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      landShare: landShare ?? this.landShare,
      monthlyDues: monthlyDues ?? this.monthlyDues,
      houseType: houseType ?? this.houseType,
      isResident: isResident ?? this.isResident,
      activationStatus: activationStatus ?? this.activationStatus,
      warnings: warnings,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      createdAt: createdAt ?? this.createdAt,
      occupancyStatus: occupancyStatus ?? this.occupancyStatus,
      tenantFullName: clearTenant
          ? null
          : (tenantFullName ?? this.tenantFullName),
      tenantEmail: clearTenant ? null : (tenantEmail ?? this.tenantEmail),
      tenantPhone: clearTenant ? null : (tenantPhone ?? this.tenantPhone),
      virtualIban: virtualIban ?? this.virtualIban,
      householdResidents: householdResidents ?? this.householdResidents,
      operationalDuesBalance:
          operationalDuesBalance ?? this.operationalDuesBalance,
      capitalDuesBalance: capitalDuesBalance ?? this.capitalDuesBalance,
      advanceBalance: advanceBalance ?? this.advanceBalance,
      primaryResponsibleName: clearPrimaryResponsible
          ? null
          : (primaryResponsibleName ?? this.primaryResponsibleName),
      primaryResponsibleRole: clearPrimaryResponsible
          ? null
          : (primaryResponsibleRole ?? this.primaryResponsibleRole),
      primaryResponsiblePhone: clearPrimaryResponsible
          ? null
          : (primaryResponsiblePhone ?? this.primaryResponsiblePhone),
      primaryResponsibleEmail: clearPrimaryResponsible
          ? null
          : (primaryResponsibleEmail ?? this.primaryResponsibleEmail),
      primaryResponsibleMemberId: clearPrimaryResponsible
          ? null
          : (primaryResponsibleMemberId ?? this.primaryResponsibleMemberId),
      ownerPersonId: ownerPersonId ?? this.ownerPersonId,
      tenantPersonId: clearTenant
          ? null
          : (tenantPersonId ?? this.tenantPersonId),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'unit_id': unitId,
      'site_id': siteId,
      'block': block,
      'unit_no': unitNo,
      'floor': floor,
      'owner_full_name': ownerFullName,
      'email': email,
      'phone': phone,
      'land_share': landShare,
      'monthly_dues': monthlyDues.toString(),
      'house_type': houseType,
      'is_resident': isResident,
      if (activationStatus != null) 'activation': {'status': activationStatus},
      'must_change_password': mustChangePassword,
      'created_at': createdAt.toIso8601String(),
      'occupancy_status': occupancyStatus,
      'tenant_full_name': tenantFullName,
      'tenant_email': tenantEmail,
      'tenant_phone': tenantPhone,
      'household_residents': householdResidents.map((m) => m.toJson()).toList(),
      'operational_dues_balance': operationalDuesBalance.toString(),
      'capital_dues_balance': capitalDuesBalance.toString(),
      'primary_responsible_name': primaryResponsibleName,
      'primary_responsible_role': primaryResponsibleRole,
      'primary_responsible_phone': primaryResponsiblePhone,
      'primary_responsible_email': primaryResponsibleEmail,
      'primary_responsible_member_id': primaryResponsibleMemberId,
    };
  }
}
