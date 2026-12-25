/// Land shares of a site's flats. A flat's share is shown as `share/total`,
/// where the total is the sum over the site's flats.
library;

import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// The share of an `x` or `x/total` label, or null when it has none.
int? landShareValue(String label) {
  final value = int.tryParse(label.split('/').first.trim());
  return value == null || value <= 0 ? null : value;
}

/// `share/total` for a flat, given the labels of the site's other flats.
String landShareLabel(int share, Iterable<String> otherLabels) =>
    '$share/${otherLabels.fold<int>(share, (sum, label) => sum + (landShareValue(label) ?? 0))}';

/// The site's usual share: the median of the flats' shares.
int? usualLandShare(Iterable<String> labels) {
  final values = labels.map(landShareValue).nonNulls.toList()..sort();
  return values.isEmpty ? null : values[values.length ~/ 2];
}

/// What an empty share field means for [unit] (null for a new flat).
String landShareHelp(HomeOwnerItem? unit, Iterable<HomeOwnerItem> siteUnits) {
  const base = 'Ortak giderler bu paya göre bölünür.';
  final current = landShareValue(unit?.landShare ?? '');
  if (current == null) {
    return '$base Boş bırakılırsa sitenin olağan payı kullanılır.';
  }
  final usual = usualLandShare(siteUnits.map((h) => h.landShare));
  final warning = usual != null && isLandShareOutlier(current, usual)
      ? ' Dikkat: sitedeki olağan pay $usual; bu dairenin payı çok farklı.'
      : '';
  return '$base Boş bırakılırsa dairenin mevcut payı ($current) korunur.$warning';
}

/// The flats whose share is far from the site's usual one.
List<HomeOwnerItem> landShareOutliers(List<HomeOwnerItem> siteUnits) {
  final usual = usualLandShare(siteUnits.map((h) => h.landShare));
  if (usual == null) return const [];
  return siteUnits.where((h) {
    final share = landShareValue(h.landShare);
    return share != null && isLandShareOutlier(share, usual);
  }).toList();
}

/// Whether [share] differs from [usual] by a factor of four or more.
bool isLandShareOutlier(int share, int usual) =>
    share * 4 <= usual || usual * 4 <= share;
