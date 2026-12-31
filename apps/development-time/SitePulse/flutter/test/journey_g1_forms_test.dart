import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';

void main() {
  // covers: SC-01-01-91
  test('an e-mail with a double dot in the domain is refused', () {
    expect(validatePersonEmail('ad@ornek..com', required: false), isNotNull);
    expect(validatePersonEmail('ad@alt.ornek.com', required: false), isNull);
  });
}
