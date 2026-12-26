/// Wording shown where one role hands work to another.
abstract final class HandoffStrings {
  static String temporaryPasswordValidUntil(DateTime expiresAt) {
    final local = expiresAt.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return 'Geçici şifre son geçerlilik: ${two(local.day)}.${two(local.month)}.'
        '${local.year} ${two(local.hour)}:${two(local.minute)}';
  }

  static const String accrualPastDueDate =
      'Son ödeme tarihi geçmiş: bu borçlar hemen gecikmiş sayılır. İleri bir tarih seçin.';

  static const String emailTaken =
      'Bu e-posta adresi başka bir hesapta kullanılıyor.';

  static String registrationWarningRegisteredOwner(String ownerName) =>
      'Bu dairenin kayıtlı maliki var${ownerName.isEmpty ? '' : ' ($ownerName)'}. '
      'Onaylamak dairenin sakin kaydını güncelleyebilir.';
}
