/// User-facing Turkish messages for pre-submit previews and blocker warnings.
abstract final class PresubmitStrings {
  static String transferSplitAmounts({
    required int oldOwnerDays,
    required String oldOwnerAmount,
    required int newOwnerDays,
    required String newOwnerAmount,
    required String totalAmount,
  }) =>
      '\nEski malik payı ($oldOwnerDays gün): $oldOwnerAmount'
      '\nYeni malik payı ($newOwnerDays gün): $newOwnerAmount'
      ' (Toplam: $totalAmount)';

  static const reserveCardScopeNote =
      'Tüm projelerin toplamıdır; hakediş ödeme limiti proje bazlıdır.';

  static String projectAvailableBalanceTitle(String available) =>
      'Bu projede kullanılabilir bakiye: $available';

  static String projectAvailableBalanceMessage({
    required String collected,
    required String disbursed,
    String? excessAmount,
  }) {
    final base =
        'Tahsil edilen: $collected • Ödenen: $disbursed. '
        'Hakediş ödemesi yalnızca bu projenin bakiyesiyle sınırlıdır.';
    return excessAmount == null
        ? base
        : '$base Girilen tutar proje bakiyesini $excessAmount aşıyor.';
  }

  static String installmentPreviewWithLast({
    required int equalCount,
    required String equalAmount,
    required String lastAmount,
  }) =>
      'Taksit tutarı: $equalCount × $equalAmount, son taksit: $lastAmount';

  static String installmentPreviewList(String items) =>
      'Taksit tutarları: $items';

  static const missingLegalBasisBadge = 'Hukuki dayanak eksik';

  static String missingLegalBasisWarning(String periods) =>
      '\n\nUyarı: Şu dönemler için hukuki dayanak eksik: $periods. '
      'Dosya açılabilir, ancak icra takibi ve delil dosyası için onaylı '
      'işletme projesi, demirbaş/yatırım projesi veya ısınma paylaşım kaydı gereklidir.';

  static const heatOwnerMissingTitle = 'Onay için kat maliki veya sakin gerekli';
  static const heatPreviewIssueTitle = 'Onay öncesinde düzeltilmesi gereken sorun';
  static const heatGoToUnitForOwner = 'Malik eklemek için daireye git';

  static String heatGoToUnitForOwnerLabel(int count) =>
      count > 1 ? '$heatGoToUnitForOwner ($count daire)' : heatGoToUnitForOwner;
}
