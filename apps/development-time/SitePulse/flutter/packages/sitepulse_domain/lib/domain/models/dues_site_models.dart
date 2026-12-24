part of 'dues_models.dart';

class TenantSiteItem {
  final String id;
  final String name;
  final String city;
  final String address;
  final String status;
  final String planType;
  final int totalUnits;
  final Decimal monthlyCollectionVolume;
  final String adminName;
  final String adminEmail;
  final String adminPhone;
  final int actionCount;
  final List<String> blocks;

  const TenantSiteItem({
    required this.id,
    required this.name,
    required this.city,
    required this.address,
    required this.status,
    required this.planType,
    required this.totalUnits,
    required this.monthlyCollectionVolume,
    required this.adminName,
    required this.adminEmail,
    required this.adminPhone,
    this.actionCount = 0,
    this.blocks = const ['A Blok', 'B Blok'],
  });

  TenantSiteStatus get siteStatus => TenantSiteStatus.fromCode(status);
  TenantPlanType get plan => TenantPlanType.fromCode(planType);

  /// Invariant: A site has actions if it has registered units, financial collection volume,
  /// or logged operational actions. Sites with hasActions == false are eligible for deletion.
  bool get hasActions =>
      actionCount > 0 ||
      totalUnits > 0 ||
      monthlyCollectionVolume > Decimal.zero;

  /// True when the site has a real manager account assigned (not blank or "Unassigned").
  bool get hasAssignedManager {
    final email = adminEmail.trim();
    final name = adminName.trim();
    return email.isNotEmpty &&
        email.toLowerCase() != 'unassigned' &&
        name.isNotEmpty &&
        name.toLowerCase() != 'unassigned';
  }

  TenantSiteItem copyWith({
    String? id,
    String? name,
    String? city,
    String? address,
    String? status,
    String? planType,
    int? totalUnits,
    Decimal? monthlyCollectionVolume,
    String? adminName,
    String? adminEmail,
    String? adminPhone,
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
      adminName: adminName ?? this.adminName,
      adminEmail: adminEmail ?? this.adminEmail,
      adminPhone: adminPhone ?? this.adminPhone,
      actionCount: actionCount ?? this.actionCount,
      blocks: blocks ?? this.blocks,
    );
  }
}

/// Platform-wide SaaS metrics from `GET /api/v1/saas/stats` (STORY-03-02).
class SaasGlobalStats {
  final int totalSites;
  final int activeSites;
  final int totalUnits;
  final Decimal monthlyCollectionVolume;

  const SaasGlobalStats({
    required this.totalSites,
    required this.activeSites,
    required this.totalUnits,
    required this.monthlyCollectionVolume,
  });

  factory SaasGlobalStats.fromJson(Map<String, dynamic> json) {
    return SaasGlobalStats(
      totalSites: (json['total_sites'] as num?)?.toInt() ?? 0,
      activeSites: (json['active_sites'] as num?)?.toInt() ?? 0,
      totalUnits: (json['total_units'] as num?)?.toInt() ?? 0,
      monthlyCollectionVolume: readDecimal(json, 'monthly_collection_volume'),
    );
  }
}
