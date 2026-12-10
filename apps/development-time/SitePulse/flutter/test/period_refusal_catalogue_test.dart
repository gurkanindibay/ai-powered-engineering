import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';

void main() {
  group('PeriodRefusalCatalogue (RC-1..RC-10, UX-2, FB-3)', () {
    test('parses every RC-1 through RC-10 code without prefix collision', () {
      for (final code in PeriodRefusalCode.values) {
        final parsed = PeriodRefusalCatalogue.parseCode('${code.code}: backend error');
        expect(parsed, code);
      }
      expect(PeriodRefusalCatalogue.parseCode('no rc code here'), isNull);
    });

    // covers: SC-07-12-97
    test('provides Turkish message and offered alternative for every RC code', () {
      for (final code in PeriodRefusalCode.values) {
        final entry = PeriodRefusalCatalogue.forCode(
          code,
          checks: 'C2, C5',
          blockerCount: 2,
        );
        expect(entry.messageTr, isNotEmpty);
        expect(entry.alternativeLabelTr, isNotEmpty);
        expect(entry.ruleId, isNotEmpty);
      }
      expect(
        PeriodRefusalCatalogue.resolve('RC-6: closed month')?.messageTr,
        'Bu ödeme kapalı bir aya ait. Ters kayıt ve bugünün tarihiyle yeni ödeme oluşturulabilir.',
      );
      expect(
        PeriodRefusalCatalogue.resolve('RC-10: 2 checks', blockerCount: 2, checks: 'C2, C5')
            ?.messageTr,
        '2 engel var: C2, C5.',
      );
    });
  });
}
