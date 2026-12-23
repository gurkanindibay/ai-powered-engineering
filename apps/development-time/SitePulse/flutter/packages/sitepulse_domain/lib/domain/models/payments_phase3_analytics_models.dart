part of 'payments_phase3_models.dart';

class MonthlyKpi {
  final String month;
  final Decimal principalDue;
  final Decimal? collectionRate;
  final Decimal? onTimeRate;
  final Decimal? dsoDays;
  const MonthlyKpi(this.month, this.principalDue, this.collectionRate, this.onTimeRate, this.dsoDays);
  factory MonthlyKpi.fromJson(Map<String, dynamic> j) => MonthlyKpi(
        _s(j, 'month'),
        readDecimal(j, 'principal_due'),
        readDecimalOrNull(j, 'collection_rate'),
        readDecimalOrNull(j, 'on_time_rate'),
        readDecimalOrNull(j, 'dso_days'),
      );
}

class AtRiskUnitItem {
  final String unitLabel;
  final int score;
  final String tier;
  final Decimal overdue;
  final String unitId;
  const AtRiskUnitItem(this.unitLabel, this.score, this.tier, this.overdue, {this.unitId = ''});
  factory AtRiskUnitItem.fromJson(Map<String, dynamic> j) =>
      AtRiskUnitItem(_s(j, 'unit_label'), _i(j, 'score'), _s(j, 'tier'), readDecimal(j, 'overdue_amount'), unitId: _s(j, 'unit_id'));
}

/// Amount collected through one channel and its share of all collections.
class ChannelShareItem {
  final String channel;
  final Decimal amount;
  final Decimal? share;
  const ChannelShareItem(this.channel, this.amount, this.share);
  factory ChannelShareItem.fromJson(Map<String, dynamic> j) => ChannelShareItem(
      _s(j, 'channel'), readDecimal(j, 'amount'), readDecimalOrNull(j, 'share_percent'));
}

class CollectionAnalyticsData {
  final List<MonthlyKpi> months;
  final Decimal? digitalShare;
  final Decimal? zeroTouchShare;
  final Decimal? trailingRate;
  final List<AtRiskUnitItem> atRisk;
  final List<ChannelShareItem> channels;
  const CollectionAnalyticsData({this.channels = const [], required this.months, this.digitalShare, this.zeroTouchShare, this.trailingRate, required this.atRisk});
  factory CollectionAnalyticsData.fromJson(Map<String, dynamic> j) => CollectionAnalyticsData(
        months: _list(j['months']).map(MonthlyKpi.fromJson).toList(),
        digitalShare: readDecimalOrNull(j, 'digital_share_percent'),
        zeroTouchShare: readDecimalOrNull(j, 'zero_touch_share_percent'),
        trailingRate: readDecimalOrNull(j, 'trailing_collection_rate'),
        atRisk: _list(j['at_risk_units']).map(AtRiskUnitItem.fromJson).toList(),
        channels: _list(j['channels']).map(ChannelShareItem.fromJson).toList(),
      );
}
