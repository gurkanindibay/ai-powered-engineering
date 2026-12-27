import 'dues_models.dart';

/// A period's one next action and who takes it; no owner when nothing is due.
class PeriodNextStep {
  const PeriodNextStep(this.action, [this.owner]);

  final String action;
  final String? owner;
}

/// UX-1 for a fiscal year: its one next step and who takes it.
PeriodNextStep fiscalYearNextStep(
  String state, {
  required bool accountantCloses,
}) {
  final closer = accountantCloses ? 'Muhasebeci' : 'Yönetici';
  return switch (state) {
    'OPEN' => PeriodNextStep('Ayları bittikçe sırayla kapatın', closer),
    'CLOSING' => PeriodNextStep('Yıl sonu kapanışını yapın', closer),
    'CLOSED' => const PeriodNextStep('Yılı denetleyip imzalayın', 'Denetçi'),
    'AUDITED' => const PeriodNextStep(
      'Genel kurul kararını kaydedin',
      'Yönetici',
    ),
    'LOCKED' => const PeriodNextStep('Bekleyen işlem yok'),
    _ => const PeriodNextStep('Sayfayı yenileyin', 'Yönetici'),
  };
}

const _monthNames = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];

/// `2026-09` as `Eylül 2026`; other text is returned unchanged.
String periodKeyLabel(String periodKey) {
  final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(periodKey);
  final month = int.tryParse(match?.group(2) ?? '') ?? 0;
  if (month < 1 || month > 12) return periodKey;
  return '${_monthNames[month - 1]} ${match!.group(1)}';
}

/// Calendar order for period labels such as "Ekim 2026".
int comparePeriodLabels(String a, String b) {
  int key(String label) {
    final parts = label.split(' ');
    return (int.tryParse(parts.last) ?? 0) * 12 +
        _monthNames.indexOf(parts.first);
  }

  final order = key(a).compareTo(key(b));
  return order != 0 ? order : a.compareTo(b);
}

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

  /// CL-3: with an accountant assigned, the site manager cannot close.
  ///
  /// This answers for the manager only; the period list that asks it is shown
  /// to no other role. The accountant closes from `CloseMonthCard`, which takes
  /// `viewerIsAccountant`.
  bool canClose(DuesPeriodItem period) =>
      period.isActive && !period.accountantCloses;

  static String _closer(DuesPeriodItem period) =>
      period.accountantCloses ? 'Muhasebeci' : _manager;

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

  /// Every closed month after [period], oldest first (RO-1, RC-7).
  List<DuesPeriodItem> laterClosedPeriods(DuesPeriodItem period) => [
    for (final candidate in _periods)
      if (candidate.id != period.id &&
          (candidate.periodStatus == DuesPeriodStatus.closed ||
              candidate.periodStatus == DuesPeriodStatus.locked ||
              candidate.periodStatus == DuesPeriodStatus.reopened) &&
          _monthIndex(candidate) > _monthIndex(period))
        candidate,
  ]..sort((a, b) => _monthIndex(a).compareTo(_monthIndex(b)));

  /// RC-7 alternative: a month with later closed months can be requested
  /// together with them, as one request, while all of them are plainly closed.
  bool canRequestReopenTogether(DuesPeriodItem period) {
    if (period.periodStatus != DuesPeriodStatus.closed ||
        hasPendingReopen(period)) {
      return false;
    }
    final later = laterClosedPeriods(period);
    return later.isNotEmpty &&
        later.every(
          (candidate) =>
              candidate.periodStatus == DuesPeriodStatus.closed &&
              !hasPendingReopen(candidate),
        );
  }

  bool canRequestReopen(DuesPeriodItem period) =>
      period.periodStatus == DuesPeriodStatus.closed &&
      !hasPendingReopen(period) &&
      laterClosedPeriod(period) == null;

  /// The simple-mode state label (SM-4). A draft month shows none.
  static String? stateLabel(DuesPeriodStatus status) => switch (status) {
    DuesPeriodStatus.draft => null,
    DuesPeriodStatus.active => 'AÇIK',
    DuesPeriodStatus.closed => 'KAPALI',
    DuesPeriodStatus.reopened => 'DÜZELTİLİYOR',
    DuesPeriodStatus.locked => 'KİLİTLİ',
    DuesPeriodStatus.unknown => 'BİLİNMİYOR',
  };

  /// [monthTitle] for resident screens: an open month is the normal case, so
  /// its bookkeeping state is not printed (#2003).
  static String residentMonthTitle(String month, String? statusCode) =>
      statusCode != null &&
          DuesPeriodStatus.fromCode(statusCode) == DuesPeriodStatus.active
      ? month
      : monthTitle(month, statusCode);

  /// A debt's month with its state label, such as `2026-11 · KAPALI`. A draft
  /// month, or one with no record, shows the month alone.
  static String monthTitle(String month, String? statusCode) {
    if (statusCode == null) return month;
    final label = stateLabel(DuesPeriodStatus.fromCode(statusCode));
    return label == null ? month : '$month · $label';
  }

  static const _manager = 'Yönetici';

  /// UX-1: whether a month has ended is the server's check, so an open month
  /// names the step without claiming it can be taken today.
  PeriodNextStep nextStep(DuesPeriodItem period) {
    if (hasPendingReopen(period)) {
      return const PeriodNextStep(
        'Yeniden açma isteğine karar verin',
        'Denetçi veya ikinci yönetici',
      );
    }
    return switch (period.periodStatus) {
      DuesPeriodStatus.draft => const PeriodNextStep(
        'Aidatı tahakkuk ettirin',
        _manager,
      ),
      DuesPeriodStatus.active => PeriodNextStep(
        'Ay bitince kapatın',
        _closer(period),
      ),
      DuesPeriodStatus.reopened => PeriodNextStep(
        'Düzeltip yeniden kapatın',
        _closer(period),
      ),
      DuesPeriodStatus.closed =>
        period.reviewStatus == 'REVIEWED'
            ? const PeriodNextStep('Bekleyen işlem yok')
            : const PeriodNextStep('Kapanan ayı inceleyin', 'Denetçi'),
      DuesPeriodStatus.locked => const PeriodNextStep('Bekleyen işlem yok'),
      DuesPeriodStatus.unknown => const PeriodNextStep(
        'Sayfayı yenileyin',
        _manager,
      ),
    };
  }

  /// UX-2: why each disabled action of [period] is unavailable, with the
  /// allowed alternative.
  List<String> unavailableReasons(DuesPeriodItem period) {
    final status = period.periodStatus;
    final sealed =
        status == DuesPeriodStatus.closed || status == DuesPeriodStatus.locked;
    final later = laterClosedPeriod(period);
    final reopen = switch (status) {
      DuesPeriodStatus.closed when hasPendingReopen(period) =>
        'bekleyen bir istek var; kararı bekleyin',
      DuesPeriodStatus.closed when later != null =>
        'önce ${later.periodName} yeniden açılmalı; düzeltmeyi açık ayda yapın',
      DuesPeriodStatus.closed => null,
      DuesPeriodStatus.locked =>
        'kilitli dönem açılamaz; düzeltmeyi açık ayda yapın',
      DuesPeriodStatus.draft => null,
      _ => 'yalnızca kapalı dönem için istenir',
    };
    return [
      if (sealed)
        'Tahakkuk: kapalı döneme borç eklenmez; düzeltmeyi açık ayda yapın.',
      if (status == DuesPeriodStatus.draft)
        'Kapatma: önce aidatı tahakkuk ettirin.',
      if (period.isActive && period.accountantCloses)
        'Kapatma: bu sitede dönemleri atanmış muhasebeci kapatır.',
      if (reopen != null) 'Yeniden açma: $reopen.',
    ];
  }

  /// One plain sentence telling the manager what the period's state means and
  /// what they can do next.
  String guidance(DuesPeriodItem period) {
    switch (period.periodStatus) {
      case DuesPeriodStatus.draft:
        return 'Henüz tahakkuk yapılmadı. Tahakkuk ettiğinizde dönem açılır.';
      case DuesPeriodStatus.reopened:
      case DuesPeriodStatus.active:
        if (period.accountantCloses) {
          return 'Açık. Ödemeler ve düzeltmeler bu döneme işlenir. Dönemi '
              'atanmış muhasebeci kapatır.';
        }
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
                'yeniden açılmalı; dönemler yeniden eskiye doğru açılır. '
                'İkisini tek talepte isteyebilirsiniz.';
          }
          return 'Kapalı. ${later.periodName} dönemi tamamlanmadan yeniden '
              'açılamaz; açık dönemde düzeltme yapın.';
        }
        return 'Kapalı; raporu sabitlendi. Geç ödemeler yine kabul edilir ve '
            'açık aya işlenir, bunun için yeniden açmanız gerekmez.';
    }
  }
}
