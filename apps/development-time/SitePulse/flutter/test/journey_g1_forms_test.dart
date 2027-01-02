import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';

void main() {
  // covers: SC-01-01-91, SC-03-03-09
  test('an e-mail with a double dot in the domain is refused', () {
    for (final email in ['a..b@ornek.com', '.ab@ornek.com', 'ab.@ornek.com']) {
      expect(validatePersonEmail(email), isNotNull);
    }
    expect(validatePersonEmail('ad@ornek..com', required: false), isNotNull);
    expect(validatePersonEmail('ad@alt.ornek.com', required: false), isNull);
  });
}
