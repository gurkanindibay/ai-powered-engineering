import 'dues_models.dart';

/// Close / reopen rules for a site's billing periods, mirroring the backend:
/// months close oldest first and reopen newest first.
///
/// * Closing an open month also closes every earlier open month, in order.
/// * Only the newest closed month can be reopened; an earlier one waits until
///   every later closed month has been reopened.
class DuesPeriodLifecycle {
  DuesPeriodLifecycle(
    Iterable<DuesPeriodItem> periods, {
    Set<String> pendingReopenPeriodIds = const {},
  }) : _periods = List.of(periods)..sort(_byMonth),
       _pendingReopen = pendingReopenPeriodIds;

  final List<DuesPeriodItem> _periods;
  final Set<String> _pendingReopen;

  static int _monthIndex(DuesPeriodItem period) =>
      period.dueDate.year * 12 + period.dueDate.month;

  static int _byMonth(DuesPeriodItem a, DuesPeriodItem b) =>
      _monthIndex(a).compareTo(_monthIndex(b));

  /// Periods ordered from the oldest month to the newest.
  List<DuesPeriodItem> get chronological => List.unmodifiable(_periods);

  bool hasPendingReopen(DuesPeriodItem period) =>
      _pendingReopen.contains(period.id);

  /// Open months before [period] that closing it would close as well, oldest
  /// first. Empty when [period] is the oldest open month.
  List<DuesPeriodItem> earlierOpenPeriods(DuesPeriodItem period) => [
    for (final candidate in _periods)
      if (candidate.id != period.id &&
          candidate.isActive &&
          _monthIndex(candidate) < _monthIndex(period))
        candidate,
  ];

  bool canClose(DuesPeriodItem period) => period.isActive;

  /// The newest closed month after [period], which must be reopened first.
  DuesPeriodItem? laterClosedPeriod(DuesPeriodItem period) {
    for (final candidate in _periods.reversed) {
      if (candidate.id != period.id &&
          (candidate.periodStatus == DuesPeriodStatus.closed ||
              candidate.periodStatus == DuesPeriodStatus.locked ||
              candidate.periodStatus == DuesPeriodStatus.reopened) &&
          _monthIndex(candidate) > _monthIndex(period)) {
        return candidate;
      }
    }
    return null;
  }

  bool canRequestReopen(DuesPeriodItem period) =>
      period.periodStatus == DuesPeriodStatus.closed &&
      !hasPendingReopen(period) &&
      laterClosedPeriod(period) == null;

  /// One plain sentence telling the manager what the period's state means and
  /// what they can do next.
  String guidance(DuesPeriodItem period) {
    switch (period.periodStatus) {
      case DuesPeriodStatus.draft:
        return 'Henüz tahakkuk yapılmadı. Tahakkuk ettiğinizde dönem açılır.';
      case DuesPeriodStatus.reopened:
      case DuesPeriodStatus.active:
        final earlier = earlierOpenPeriods(period);
        if (earlier.isNotEmpty) {
          final names = earlier.map((p) => p.periodName).join(', ');
          return 'Açık. Kapatırsanız önce $names kapatılır; dönemler eskiden '
              'yeniye sırayla kapanır.';
        }
        return 'Açık. Ödemeler ve düzeltmeler bu döneme işlenir. Ay bitince '
            'kapatarak raporunu sabitleyin.';
      case DuesPeriodStatus.locked:
        return 'Kilitli. Bu dönem yeniden açılamaz; açık dönemde düzeltme yapın.';
      case DuesPeriodStatus.unknown:
        return 'Dönem durumu bilinmiyor. Yenileyin veya destek alın.';
      case DuesPeriodStatus.closed:
        if (hasPendingReopen(period)) {
          return 'Kapalı. Yeniden açma isteği Finans Masası > Talepler '
              'bölümünde onay bekliyor.';
        }
        final later = laterClosedPeriod(period);
        if (later != null) {
          if (later.periodStatus == DuesPeriodStatus.closed) {
            return 'Kapalı. Yeniden açmak için önce ${later.periodName} '
                'yeniden açılmalı; dönemler yeniden eskiye doğru açılır.';
          }
          return 'Kapalı. ${later.periodName} dönemi tamamlanmadan yeniden '
              'açılamaz; açık dönemde düzeltme yapın.';
        }
        return 'Kapalı; raporu sabitlendi. Geç ödemeler yine kabul edilir ve '
            'açık aya işlenir, bunun için yeniden açmanız gerekmez.';
    }
  }
}
