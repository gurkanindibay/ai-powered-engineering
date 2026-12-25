import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';

void main() {
  // covers: SC-03-03-05
  test('Turkish letters are transliterated, not dropped', () {
    expect(foldTurkish('PO Test Çınar Sitesi'), 'po test cinar sitesi');
    expect(foldTurkish('İĞÜŞÖÇ ığüşöç'), 'igusoc igusoc');
  });

  test('optional manager phone rejects text without digits', () {
    expect(validateTrMobile('', required: false), isNull);
    expect(validateTrMobile('abc', required: false), isNotNull);
    expect(validateTrMobile('+90 532 111 22 33', required: false), isNull);
  });
}
