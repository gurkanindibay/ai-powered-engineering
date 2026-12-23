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
  final Decimal? _collectedAmount;
  final Decimal? _overdueAmount;
  Decimal get collectedAmount => _collectedAmount ?? Decimal.zero;
  Decimal get overdueAmount => _overdueAmount ?? Decimal.zero;
  final String adminName;
  final String adminEmail;
  final String adminPhone;

  /// True while the manager still has a temporary password; null when unknown.
  final bool? adminMustChangePassword;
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
    Decimal? collectedAmount,
    Decimal? overdueAmount,
    required this.adminName,
    required this.adminEmail,
    required this.adminPhone,
    this.adminMustChangePassword,
    this.actionCount = 0,
    this.blocks = const ['A Blok', 'B Blok'],
  })  : _collectedAmount = collectedAmount,
        _overdueAmount = overdueAmount;

  TenantSiteStatus get siteStatus => TenantSiteStatus.fromCode(status);
  TenantPlanType get plan => TenantPlanType.fromCode(planType);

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
    bool? adminMustChangePassword,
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
      adminMustChangePassword:
          adminMustChangePassword ?? this.adminMustChangePassword,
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
  })  : _collectedAmount = collectedAmount,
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
