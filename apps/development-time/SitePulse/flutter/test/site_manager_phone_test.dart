import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';

void main() {
  test('optional manager phone rejects text without digits', () {
    expect(validateTrMobile('', required: false), isNull);
    expect(validateTrMobile('abc', required: false), isNotNull);
    expect(validateTrMobile('+90 532 111 22 33', required: false), isNull);
  });
}
