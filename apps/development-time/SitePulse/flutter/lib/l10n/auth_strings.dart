/// Sign-in messages.
abstract final class AuthStrings {
  /// The server's refusal, lower-cased, for that case.
  static const passwordAccountRefusal =
      'sign in with your existing method before linking a google identity';

  /// Google sign-in on an e-mail that already has a password account.
  static const googleSignInPasswordAccount =
      'Bu e-posta adresiyle şifreli bir hesap var. E-posta ve şifrenizle giriş '
      'yapın. Google hesabı bağlama henüz uygulama içinden yapılamıyor.';
}
