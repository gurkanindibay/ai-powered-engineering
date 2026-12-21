/// Catalogue of period and fiscal-year refusal messages (RC-1 through RC-10,
/// UX-2, FB-3) matching `docs/payments/PERIOD_AND_YEAR_CLOSE_ANALYSIS.md`.
enum PeriodRefusalCode {
  rc1('RC-1', 'CL-1'),
  rc2('RC-2', 'CL-1'),
  rc3('RC-3', 'CL-1'),
  rc4('RC-4', 'CL-1'),
  rc5('RC-5', 'CL-1, RT-1'),
  rc6('RC-6', 'CL-1, PY-2'),
  rc7('RC-7', 'RO-1'),
  rc8('RC-8', 'FY-5'),
  rc9('RC-9', 'C2'),
  rc10('RC-10', 'C1-C10');

  const PeriodRefusalCode(this.code, this.ruleId);

  final String code;
  final String ruleId;
}

/// Outcome of a request that a period rule can refuse.
typedef RefusableResult = ({bool ok, PeriodRefusalCode? refusal});

class PeriodRefusalMessage {
  const PeriodRefusalMessage({
    required this.code,
    required this.messageTr,
    required this.alternativeLabelTr,
  });

  final PeriodRefusalCode code;
  final String messageTr;
  final String alternativeLabelTr;

  String get ruleId => code.ruleId;
}

class PeriodRefusalCatalogue {
  const PeriodRefusalCatalogue._();

  static final RegExp _rcPattern = RegExp(r'\bRC-(10|[1-9])\b');

  /// Extracts the `RC-N` code from an API error string or code.
  static PeriodRefusalCode? parseCode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final match = _rcPattern.firstMatch(raw);
    if (match == null) return null;
    final matched = match.group(0);
    for (final value in PeriodRefusalCode.values) {
      if (value.code == matched) return value;
    }
    return null;
  }

  /// Returns the Turkish dative suffix (`'a` or `'e`) based on the last vowel.
  static String _dativeSuffix(String word) {
    final v = _lastVowel(word);
    return switch (v) {
      'e' || 'i' || 'ö' || 'ü' => "'e",
      _ => "'a",
    };
  }

  /// Returns the Turkish accusative suffix (`'ı`, `'i`, `'u`, or `'ü`).
  static String _accusativeSuffix(String word) {
    final v = _lastVowel(word);
    return switch (v) {
      'e' || 'i' => "'i",
      'o' || 'u' => "'u",
      'ö' || 'ü' => "'ü",
      _ => "'ı",
    };
  }

  static String _lastVowel(String word) {
    const vowels = {'a', 'e', 'ı', 'i', 'o', 'ö', 'u', 'ü'};
    final lower = word.toLowerCase();
    for (var i = lower.length - 1; i >= 0; i--) {
      final ch = lower[i];
      if (vowels.contains(ch)) return ch;
    }
    return 'a';
  }

  /// Returns the localized Turkish refusal message and offered alternative for
  /// [code] (UX-2, FB-3). Never fabricates sample dates when context is null.
  static PeriodRefusalMessage forCode(
    PeriodRefusalCode code, {
    String? period,
    String? month,
    String? laterMonth,
    String? earlierMonth,
    String? valueDate,
    String? year,
    int? blockerCount,
    String? checks,
  }) {
    return switch (code) {
      PeriodRefusalCode.rc1 => PeriodRefusalMessage(
          code: code,
          messageTr: period != null && valueDate != null
              ? '$period kapalı. Ödeme bugünün tarihiyle, valör tarihi $valueDate olarak kaydedilecek. Kapanacak borçlar dağılım önizlemesinde gösterilir.'
              : 'Bu dönem kapalı. Ödeme bugünün tarihiyle ve valör tarihi korunarak kaydedilecek.',
          alternativeLabelTr: 'Bugünün tarihiyle kaydet',
        ),
      PeriodRefusalCode.rc2 => PeriodRefusalMessage(
          code: code,
          messageTr: period != null && month != null
              ? '$period kapalı. Gider açık aya, $month${_dativeSuffix(month)} ait olarak kaydedilebilir.'
              : 'Bu dönem kapalı. Gider açık aya, ilgili döneme ait olarak kaydedilebilir.',
          alternativeLabelTr: 'Açık aya kaydet',
        ),
      PeriodRefusalCode.rc3 => PeriodRefusalMessage(
          code: code,
          messageTr: period != null
              ? '$period kapalı. Eksik borç ek tahakkuk olarak açık aya eklenir.'
              : 'Bu dönem kapalı. Eksik borç ek tahakkuk olarak açık aya eklenir.',
          alternativeLabelTr: 'Ek tahakkuk oluştur',
        ),
      PeriodRefusalCode.rc4 => PeriodRefusalMessage(
          code: code,
          messageTr:
              'Bu borç kapalı bir aya ait. Düzeltme talebi açın; onaylanınca açık aya düzeltme kaydı girer.',
          alternativeLabelTr: 'Düzeltme talebi aç',
        ),
      PeriodRefusalCode.rc5 => PeriodRefusalMessage(
          code: code,
          messageTr: month != null
              ? 'Taşınma tarihi kapalı $month ayına düşüyor. Sorumluluk devri ile $month borçları doğru kişiye aktarılacak.'
              : 'Taşınma tarihi kapalı aya düşüyor. Sorumluluk devri ile ilgili dönem borçları doğru kişiye aktarılacak.',
          alternativeLabelTr: 'Sorumluluk devri başlat',
        ),
      PeriodRefusalCode.rc6 => PeriodRefusalMessage(
          code: code,
          messageTr:
              'Bu ödeme kapalı bir aya ait. Ters kayıt ve bugünün tarihiyle yeni ödeme oluşturulabilir.',
          alternativeLabelTr: 'Ters kayıt ve yeni ödeme',
        ),
      PeriodRefusalCode.rc7 => PeriodRefusalMessage(
          code: code,
          messageTr: month != null && laterMonth != null
              ? '$month${_accusativeSuffix(month)} açmak için önce $laterMonth açılmalı. İkisini tek talepte isteyebilirsiniz.'
              : 'Bu dönemi açmak için önce sonraki kapalı dönem açılmalı. İkisini tek talepte isteyebilirsiniz.',
          alternativeLabelTr: 'İkisini birlikte iste',
        ),
      PeriodRefusalCode.rc8 => PeriodRefusalMessage(
          code: code,
          messageTr: year != null
              ? '$year kilitli; genel kurul onayladı. Düzeltme açık aya düzeltme kaydı olarak girer ve sonraki yıl sonu dosyasında listelenir.'
              : 'Bu yıl kilitli; genel kurul onayladı. Düzeltme açık aya düzeltme kaydı olarak girer ve sonraki yıl sonu dosyasında listelenir.',
          alternativeLabelTr: 'Düzeltme kaydı aç',
        ),
      PeriodRefusalCode.rc9 => PeriodRefusalMessage(
          code: code,
          messageTr: earlierMonth != null
              ? 'Önce $earlierMonth kapanmalı. İkisini birlikte kapatabilirsiniz.'
              : 'Önce önceki açık dönem kapanmalı. İkisini birlikte kapatabilirsiniz.',
          alternativeLabelTr: 'Birlikte kapat',
        ),
      PeriodRefusalCode.rc10 => PeriodRefusalMessage(
          code: code,
          messageTr: blockerCount != null && checks != null && checks.isNotEmpty
              ? '$blockerCount engel var: $checks.'
              : 'Kapanış engelleri var. Engelleri inceleyin.',
          alternativeLabelTr: 'Engelleri incele',
        ),
    };
  }

  /// Resolves an API error string into its Turkish refusal entry if it carries
  /// an `RC-N` code.
  static PeriodRefusalMessage? resolve(
    String? rawError, {
    String? period,
    String? month,
    String? laterMonth,
    String? earlierMonth,
    String? valueDate,
    String? year,
    int? blockerCount,
    String? checks,
  }) {
    final code = parseCode(rawError);
    if (code == null) return null;
    // A refused budget adoption also answers RC-3, but no charge is missing:
    // the open period has to be opened first.
    if (code == PeriodRefusalCode.rc3 &&
        rawError!.contains('before posting the budget adjustments')) {
      return const PeriodRefusalMessage(
        code: PeriodRefusalCode.rc3,
        messageTr:
            'İçinde bulunulan dönem kapalı; bütçe farklarını kaydetmeden önce dönemi açın.',
        alternativeLabelTr: 'Dönemi aç',
      );
    }
    return forCode(
      code,
      period: period,
      month: month,
      laterMonth: laterMonth,
      earlierMonth: earlierMonth,
      valueDate: valueDate,
      year: year,
      blockerCount: blockerCount,
      checks: checks,
    );
  }
}
