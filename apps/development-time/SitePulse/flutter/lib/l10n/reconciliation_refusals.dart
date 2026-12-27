import 'package:sitepulse_domain/domain/errors/app_exception.dart';

import 'app_strings.dart';
import 'english_detection.dart';

/// Translates bank reconciliation server refusal messages into Turkish so raw
/// English responses never reach the screen.
String localizeReconciliationDetail(String message, {String? code}) {
  final trimmed = message.trim();
  if (trimmed.isEmpty) return '';
  final lower = trimmed.toLowerCase();

  final settledMatch = RegExp(
    r'^statement line\s+.+?\s+was not settled:\s*(.+?)(?:\s*\((\d+)\s+line\(s\)\s+settled before the failure\))?\.?$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (settledMatch != null) {
    final rawCause = settledMatch.group(1)!.trim();
    final settledCount = settledMatch.group(2);
    final cause = _localizeSettlementCause(rawCause);
    final partialNote = settledCount != null && settledCount != '0'
        ? ' ($settledCount satır hatadan önce işlendi.)'
        : '';
    return 'Banka hareketi işlenemedi: $cause$partialNote';
  }

  if (lower.contains('has no valid unit assignment')) {
    return 'Bu banka hareketi geçerli bir daireyle eşleşmiyor. Önce "Daire Seç & Eşle" ile bir daire seçin.';
  }
  if (lower.contains('several open debtors') ||
      lower.contains('needs a debtor assignment')) {
    return 'Bu dairede birden fazla açık borçlu bulunduğu için ödemenin hangi borçluya ait olduğu seçilmelidir.';
  }
  if (lower.contains('is rejected and cannot be approved')) {
    return 'Bu banka hareketi reddedildiği için onaylanamaz.';
  }
  if (lower.contains('is already approved')) {
    return 'Bu banka hareketi zaten onaylanmış.';
  }
  if (lower.contains('is already rejected')) {
    return 'Bu banka hareketi zaten reddedilmiş.';
  }
  if (lower.contains('belongs to site') ||
      lower.contains('does not belong to site')) {
    return 'Bu kayıt seçili siteye ait değil.';
  }
  if (lower.contains('not found in this site')) {
    return 'Seçili kayıt bu sitede bulunamadı.';
  }
  if (lower.contains('unit') && lower.contains('not found')) {
    return 'Seçilen daire bulunamadı. Daireyi yeniden seçin.';
  }
  if (lower.contains('debtor') && lower.contains('not found')) {
    return 'Seçilen borçlu bulunamadı. Borçluyu yeniden seçin.';
  }
  if (lower.contains('was not found') || lower.contains('not found')) {
    return 'Banka hareketi bulunamadı. Listeyi yenileyip tekrar deneyin.';
  }
  if (lower.contains('has no open') && lower.contains('debt to settle')) {
    return 'Seçilen dairede bu borçluya ait açık aidat borcu bulunmuyor.';
  }

  final localized = AppStrings.localizedErrorMessage(code, fallback: trimmed);
  if (localized != AppStrings.unknownErrorMessage && localized != trimmed) {
    return localized;
  }
  return _looksTurkish(trimmed) ? trimmed : '';
}

final RegExp _turkishChars = RegExp('[çğışöüÇĞİŞÖÜ]');

bool _looksTurkish(String text) =>
    _turkishChars.hasMatch(text) && !readsAsEnglish(text);

String _localizeSettlementCause(String rawCause) {
  final lower = rawCause.toLowerCase();
  if (lower.contains('duplicate') || lower.contains('already processed')) {
    return 'bu kayıt daha önce işlenmiş (mükerrer kayıt).';
  }
  final localized = AppStrings.localizedErrorMessage(null, fallback: rawCause);
  if (localized != AppStrings.unknownErrorMessage && localized != rawCause) {
    return localized;
  }
  if (_looksTurkish(rawCause)) {
    return rawCause;
  }
  return 'işlem sunucu tarafından reddedildi.';
}

/// Formats a reconciliation confirmation failure for display without leaking
/// raw English server text.
String reconciliationConfirmationError(ApiException error) {
  final baseReason = error.isConflict
      ? 'Bu banka hareketi daha önce işlenmiş veya başka bir kayıtla çakışıyor.'
      : 'Sunucu onayı reddetti (${error.statusCode}).';
  final detail = localizeReconciliationDetail(error.message, code: error.code);
  if (detail.isEmpty) {
    return 'Onaylanamadı. $baseReason';
  }
  return 'Onaylanamadı. $detail';
}
