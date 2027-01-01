import 'package:intl/intl.dart';

/// Wording shown where one role hands work to another.
abstract final class HandoffStrings {
  static String temporaryPasswordValidUntil(DateTime expiresAt) {
    final stamp = DateFormat('dd.MM.yyyy HH:mm').format(expiresAt.toLocal());
    return 'Geçici şifre son geçerlilik: $stamp';
  }

  static const String accrualPastDueDate =
      'Son ödeme tarihi geçmiş: bu borçlar hemen gecikmiş sayılır. İleri bir tarih seçin.';

  static const String emailTaken =
      'Bu e-posta adresi başka bir hesapta kullanılıyor.';

  static String registrationWarningRegisteredOwner(String ownerName) =>
      'Bu dairenin kayıtlı maliki var${ownerName.isEmpty ? '' : ' ($ownerName)'}. '
      'Bu kişi dairenin kiracısı olarak kaydedilecek; malik kaydı değişmez.';
}
