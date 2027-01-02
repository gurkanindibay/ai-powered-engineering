/// Sign-in messages.
abstract final class AuthStrings {
  static const rateLimitGeneric =
      'Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar deneyin.';

  /// Delta-seconds are shown; HTTP-date and invalid values use generic guidance.
  static String? rateLimitWait(String? retryAfter) {
    final seconds = int.tryParse(retryAfter?.trim() ?? '');
    if (seconds == null || seconds <= 0) return null;
    final wait = seconds % 60 == 0 ? '${seconds ~/ 60} dakika' : '$seconds saniye';
    return 'Çok fazla deneme yapıldı. Lütfen $wait sonra tekrar deneyin.';
  }

  /// The server's refusal, lower-cased, for that case.
  static const passwordAccountRefusal =
      'sign in with your existing method before linking a google identity';

  /// Google sign-in on an e-mail that already has a password account.
  static const googleSignInPasswordAccount =
      'Bu e-posta adresiyle şifreli bir hesap var. E-posta ve şifrenizle giriş '
      'yapın.';
}
