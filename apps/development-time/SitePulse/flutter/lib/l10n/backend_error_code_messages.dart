/// Turkish wording for standard backend error codes, or `null` when [code]
/// has no dedicated mapping.
String? localizeErrorCode(String code) => switch (code) {
  'HTTP_400' ||
  'VALIDATION_FAILED' ||
  'INVALID_REQUEST' => 'Girilen bilgiler geçersiz veya eksik.',
  'HTTP_401' || 'AUTHENTICATION_REQUIRED' =>
    'Oturum açmanız gerekiyor. Lütfen tekrar giriş yapın.',
  'HTTP_403' || 'PERMISSION_DENIED' => 'Bu işlem için yetkiniz bulunmuyor.',
  'HTTP_404' ||
  'RESOURCE_NOT_FOUND' ||
  'NOT_FOUND' => 'İstenen kayıt veya kaynak bulunamadı.',
  'HTTP_409' || 'CONFLICT' => 'Bu işlem mevcut kayıtla veya durumla çakışıyor.',
  'HTTP_422' ||
  'BUSINESS_RULE_VIOLATION' => 'İşlem bina yönetim kurallarına uygun değil.',
  'STEP_UP_REQUIRED' =>
    'Güvenli işlem için şifrenizi yeniden doğrulamanız gerekiyor.',
  'PASSWORD_CHANGE_REQUIRED' =>
    'Devam etmek için şifrenizi değiştirmeniz gerekiyor.',
  'HTTP_429' =>
    'Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar deneyin.',
  'HTTP_502' || 'HTTP_503' || 'SERVICE_UNAVAILABLE' || 'SECURITY_UNAVAILABLE' =>
    'Hizmet geçici olarak kullanılamıyor. Lütfen daha sonra tekrar deneyin.',
  'HTTP_500' =>
    'Sunucuda bir hata meydana geldi. Sistem yöneticisine bildirildi.',
  'NETWORK_ERROR' =>
    'İnternet bağlantısı kurulamadı. Lütfen bağlantınızı kontrol edin.',
  'TIMEOUT' => 'İşlem zaman aşımına uğradı. Lütfen tekrar deneyin.',
  _ => null,
};
