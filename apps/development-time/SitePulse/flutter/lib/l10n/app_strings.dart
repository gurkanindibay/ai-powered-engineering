/// Shared UI strings, Turkish (the default and today the only locale).
///
/// Repeated words live here once so a wording change is one edit and a second
/// locale can be added by moving this class to ARB files
/// (`flutter gen-l10n`) without touching every screen. Screen-specific copy
/// still lives with its screen.
import 'package:sitepulse_domain/domain/errors/app_exception.dart';

class AppStrings {
  const AppStrings._();

  static const platformAdmin = 'Platform Yöneticisi';
  static const platformAdministration = 'Platform Yönetimi';
  static const enterPlatformPanel = 'Platform Paneline Gir';
  static const signInOptions = 'Çoklu Giriş Seçenekleri';
  static const cancel = 'Vazgeç';
  static const close = 'Kapat';
  static const save = 'Kaydet';
  static const delete = 'Sil';
  static const ok = 'Tamam';
  static const back = 'Geri Dön';
  static const copy = 'Kopyala';
  static const logout = 'Çıkış Yap';
  static const loading = 'Yükleniyor';
  static const offlineBanner = 'Çevrimdışısınız';

  // Shared metric and resident-summary labels (used by several screens).
  static const totalUnits = 'Toplam Daire';
  static const remainingDebt = 'Kalan Borç';
  static const tenantOccupied = 'Kiracılı';
  static const ownerOccupied = 'Malik Mukim';
  static const vacantUnit = 'Boş Daire';
  static const householdResidents = 'Hane Sakini';
  static const residentSummaryTitle = 'Sakin & Mülkiyet Durum Özeti';
  static const noManagedSiteTitle = 'Yönetilen Site Bulunmuyor';
  static const sortByUnitAscending = 'Blok ve daire no (artan)';
  static const sortByUnitDescending = 'Blok ve daire no (azalan)';
  static const sortByUnitAscendingShort = '↑ Daire';
  static const sortByUnitDescendingShort = '↓ Daire';

  /// Returns a user-friendly Turkish message for standard backend error codes.
  static String localizedErrorMessage(String? code, {String? fallback}) {
    final usableFallback = fallback?.trim().isNotEmpty == true
        ? fallback
        : null;
    if (code == 'INVALID_SERVER_RESPONSE') {
      return 'Sunucudan beklenmeyen bir yanıt alındı. Lütfen tekrar deneyin.';
    }
    if (code == 'EMAIL_ALREADY_EXISTS' || code == 'EMAIL_NOT_AVAILABLE') {
      return 'Bu e-posta adresi başka bir hesapta kullanılıyor.';
    }
    if (code == 'INTERNAL_SERVER_ERROR' || code == 'DATABASE_ERROR') {
      return 'Sunucuda bir hata meydana geldi. Sistem yöneticisine bildirildi.';
    }
    if (code == 'RATE_LIMITED') {
      return 'Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar deneyin.';
    }
    if (usableFallback != null) {
      final localized = localizeBackendMessage(usableFallback);
      if (localized != usableFallback) return localized;
      return usableFallback;
    }
    if (code == null || code.isEmpty) {
      return usableFallback ?? 'Bir hata oluştu.';
    }
    return switch (code) {
      'HTTP_400' ||
      'VALIDATION_FAILED' ||
      'INVALID_REQUEST' => 'Girilen bilgiler geçersiz veya eksik.',
      'HTTP_401' || 'AUTHENTICATION_REQUIRED' =>
        'Oturum açmanız gerekiyor. Lütfen tekrar giriş yapın.',
      'HTTP_403' || 'PERMISSION_DENIED' => 'Bu işlem için yetkiniz bulunmuyor.',
      'HTTP_404' ||
      'RESOURCE_NOT_FOUND' ||
      'NOT_FOUND' => 'İstenen kayıt veya kaynak bulunamadı.',
      'HTTP_409' ||
      'CONFLICT' => 'Bu işlem mevcut kayıtla veya durumla çakışıyor.',
      'HTTP_422' || 'BUSINESS_RULE_VIOLATION' =>
        'İşlem bina yönetim kurallarına uygun değil.',
      'STEP_UP_REQUIRED' =>
        'Güvenli işlem için şifrenizi yeniden doğrulamanız gerekiyor.',
      'PASSWORD_CHANGE_REQUIRED' =>
        'Devam etmek için şifrenizi değiştirmeniz gerekiyor.',
      'HTTP_429' =>
        'Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar deneyin.',
      'HTTP_502' ||
      'HTTP_503' ||
      'SERVICE_UNAVAILABLE' ||
      'SECURITY_UNAVAILABLE' => 'Hizmet geçici olarak kullanılamıyor. Lütfen daha sonra tekrar deneyin.',
      'HTTP_500' =>
        'Sunucuda bir hata meydana geldi. Sistem yöneticisine bildirildi.',
      'NETWORK_ERROR' =>
        'İnternet bağlantısı kurulamadı. Lütfen bağlantınızı kontrol edin.',
      'TIMEOUT' => 'İşlem zaman aşımına uğradı. Lütfen tekrar deneyin.',
      _ => usableFallback ?? 'İşlem gerçekleştirilemedi ($code).',
    };
  }

  /// Converts an exception into a localized, non-empty message for UI display.
  static String userErrorMessage(Object? error) {
    if (error is FormatException) {
      return localizedErrorMessage(null, fallback: error.message?.toString());
    }
    if (error is AppException) {
      final code =
          error.code ??
          (error is ApiException && error.message.trim().isEmpty
              ? 'HTTP_${error.statusCode}'
              : null);
      return localizedErrorMessage(code, fallback: error.message);
    }
    return localizedErrorMessage(
      null,
      fallback: error?.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
    );
  }

  /// Localizes known English database and service messages before they reach the UI.
  static String localizeBackendMessage(String message) {
    final normalized = message.toLowerCase();
    if (normalized.contains('server rejected login input')) {
      return 'Girilen bilgiler geçersiz veya eksik.';
    }
    final existingUnits = RegExp(
      r'^Units already exist in block (.+?) Blok: (.+)$',
      caseSensitive: false,
    ).firstMatch(message);
    if (existingUnits != null) {
      return 'Blok ${existingUnits.group(1)} içinde şu daireler zaten mevcut: ${existingUnits.group(2)}';
    }
    if (normalized.contains(
          'an account with this email address already exists',
        ) ||
        normalized.contains(
          'this email address cannot be used for a new account',
        ) ||
        normalized.contains('email_already_exists') ||
        normalized.contains('email_not_available') ||
        normalized.contains('uq_users_active_email_lower') ||
        normalized.contains('uq_users_email_lower') ||
        normalized.contains('users_email_key') ||
        normalized.contains('uq_persons_site_email')) {
      return 'Bu e-posta adresi başka bir hesapta kullanılıyor.';
    }
    if (normalized.contains('this site is no longer active')) {
      return 'Bu site artık aktif değil. Lütfen yöneticinizle iletişime geçin.';
    }
    if (normalized.contains('uq_persons_site_national_id_hash')) {
      return 'Bu kimlik numarası başka bir kişi kaydında kullanılıyor.';
    }
    if (normalized.contains(
      'the approver must be a different person from the requester',
    )) {
      return 'Talebi gönderen kişiden farklı bir yönetici onay vermelidir.';
    }
    return message;
  }
}
