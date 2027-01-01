@Tags(['auth'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/l10n/auth_strings.dart';

void main() {
  // covers: SC-06-03-04
  test('a password account is told to sign in with its password', () {
    expect(
      AppStrings.localizedErrorMessage(
        'CONFLICT',
        fallback: 'Sign in with your existing method before linking a Google identity',
      ),
      AuthStrings.googleSignInPasswordAccount,
    );
    expect(
      AuthStrings.googleSignInPasswordAccount,
      contains('şifrenizle giriş'),
    );
    expect(AuthStrings.googleSignInPasswordAccount, isNot(contains('bağlama')));
  });
}
