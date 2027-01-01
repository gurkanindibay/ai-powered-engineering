part of 'dues_models.dart';

/// Sign-in state of a site manager's account, as the server reports it.
class ManagerCredential {
  /// The manager has not yet replaced the temporary password.
  final bool mustChangePassword;
  final DateTime? temporaryPasswordExpiresAt;
  final bool temporaryPasswordExpired;

  const ManagerCredential({
    required this.mustChangePassword,
    this.temporaryPasswordExpiresAt,
    this.temporaryPasswordExpired = false,
  });

  /// Reads a SaaS site summary; null when the site has no manager.
  static ManagerCredential? fromSiteJson(Map<String, dynamic> json) {
    final pending = json['primary_manager_must_change_password'] as bool?;
    if (pending == null) return null;
    return ManagerCredential(
      mustChangePassword: pending,
      temporaryPasswordExpiresAt: DateTime.tryParse(
        json['primary_manager_temporary_password_expires_at'] as String? ?? '',
      ),
      temporaryPasswordExpired:
          json['primary_manager_temporary_password_expired'] == true,
    );
  }
}

class TenantSiteItem {
  final String id;
  final String name;
  final String city;
  final String address;
  final String status;
  final String planType;
  final int totalUnits;
  final Decimal monthlyCollectionVolume;
  final Decimal? _collectedAmount;
  final Decimal? _overdueAmount;
  Decimal get collectedAmount => _collectedAmount ?? Decimal.zero;
  Decimal get overdueAmount => _overdueAmount ?? Decimal.zero;
  final String adminName;
  final String adminEmail;
  final String adminPhone;

  /// True while the manager still has a temporary password; null when unknown.
  final ManagerCredential? adminCredential;
  final int actionCount;
  final List<String> blocks;
  final DateTime? createdAt;

  const TenantSiteItem({
    required this.id,
    required this.name,
    required this.city,
    required this.address,
    required this.status,
    required this.planType,
    required this.totalUnits,
    required this.monthlyCollectionVolume,
    Decimal? collectedAmount,
    Decimal? overdueAmount,
    required this.adminName,
    required this.adminEmail,
    required this.adminPhone,
    this.adminCredential,
    this.actionCount = 0,
    this.blocks = const ['A Blok', 'B Blok'],
    this.createdAt,
  }) : _collectedAmount = collectedAmount,
       _overdueAmount = overdueAmount;

  TenantSiteStatus get siteStatus => TenantSiteStatus.fromCode(status);
  TenantPlanType get plan => TenantPlanType.fromCode(planType);

  factory TenantSiteItem.fromJson(Map<String, dynamic> item) {
    final addr = item['address']?.toString() ?? '';
    final rawCity = item['city']?.toString().trim() ?? '';
    final city = rawCity.isNotEmpty
        ? rawCity
        : (addr.contains(',') ? addr.split(',').last.trim() : '');
    final blocksJson = item['blocks'] as List<dynamic>?;
    final blocks = blocksJson != null && blocksJson.isNotEmpty
        ? blocksJson.map((e) => e.toString()).toList()
        : const <String>[];
    final totalUnits = (item['total_units'] as num?)?.toInt() ?? 0;
    return TenantSiteItem(
      id: item['site_id'] as String? ?? '',
      name: item['site_name'] as String? ?? '',
      city: city,
      address: addr,
      status: item['status'] as String? ?? 'ACTIVE',
      planType: item['plan_type'] as String? ?? 'STANDARD',
      totalUnits: totalUnits,
      monthlyCollectionVolume: readDecimal(item, 'monthly_dues_volume'),
      collectedAmount: readDecimal(item, 'collected_amount'),
      overdueAmount: readDecimal(item, 'overdue_amount'),
      adminName: item['primary_manager_name'] as String? ?? '',
      adminEmail: item['primary_manager_email'] as String? ?? '',
      adminPhone: item['primary_manager_phone'] as String? ?? '',
      adminCredential: ManagerCredential.fromSiteJson(item),
      actionCount: totalUnits,
      blocks: blocks,
      createdAt: item['created_at'] is String
          ? DateTime.tryParse(item['created_at'] as String)
          : null,
    );
  }

  /// Invariant: A site has actions if it has registered units, financial collection volume,
  /// or logged operational actions. Sites with hasActions == false are eligible for deletion.
  bool get hasActions =>
      actionCount > 0 ||
      totalUnits > 0 ||
      monthlyCollectionVolume > Decimal.zero;

  TenantSiteItem copyWith({
    String? id,
    String? name,
    String? city,
    String? address,
    String? status,
    String? planType,
    int? totalUnits,
    Decimal? monthlyCollectionVolume,
    Decimal? collectedAmount,
    Decimal? overdueAmount,
    String? adminName,
    String? adminEmail,
    String? adminPhone,
    ManagerCredential? adminCredential,
    int? actionCount,
    List<String>? blocks,
  }) {
    return TenantSiteItem(
      id: id ?? this.id,
      name: name ?? this.name,
      city: city ?? this.city,
      address: address ?? this.address,
      status: status ?? this.status,
      planType: planType ?? this.planType,
      totalUnits: totalUnits ?? this.totalUnits,
      monthlyCollectionVolume:
          monthlyCollectionVolume ?? this.monthlyCollectionVolume,
      collectedAmount: collectedAmount ?? this.collectedAmount,
      overdueAmount: overdueAmount ?? this.overdueAmount,
      adminName: adminName ?? this.adminName,
      adminEmail: adminEmail ?? this.adminEmail,
      adminPhone: adminPhone ?? this.adminPhone,
      adminCredential: adminCredential ?? this.adminCredential,
      actionCount: actionCount ?? this.actionCount,
      blocks: blocks ?? this.blocks,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// Platform-wide SaaS metrics from `GET /api/v1/saas/stats` (STORY-03-02).
class SaasGlobalStats {
  final int totalSites;
  final int activeSites;
  final int totalUnits;
  final Decimal monthlyCollectionVolume;
  final Decimal? _collectedAmount;
  final Decimal? _overdueAmount;
  Decimal get collectedAmount => _collectedAmount ?? Decimal.zero;
  Decimal get overdueAmount => _overdueAmount ?? Decimal.zero;

  const SaasGlobalStats({
    required this.totalSites,
    required this.activeSites,
    required this.totalUnits,
    required this.monthlyCollectionVolume,
    Decimal? collectedAmount,
    Decimal? overdueAmount,
  }) : _collectedAmount = collectedAmount,
       _overdueAmount = overdueAmount;

  factory SaasGlobalStats.fromJson(Map<String, dynamic> json) {
    return SaasGlobalStats(
      totalSites: (json['total_sites'] as num?)?.toInt() ?? 0,
      activeSites: (json['active_sites'] as num?)?.toInt() ?? 0,
      totalUnits: (json['total_units'] as num?)?.toInt() ?? 0,
      monthlyCollectionVolume: readDecimal(json, 'monthly_collection_volume'),
      collectedAmount: readDecimal(json, 'collected_amount'),
      overdueAmount: readDecimal(json, 'overdue_amount'),
    );
  }
}
