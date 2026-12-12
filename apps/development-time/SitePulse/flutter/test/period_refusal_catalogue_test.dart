import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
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

    // covers: SC-07-12-61
    test('provides Turkish message and offered alternative without sample dates', () {
      for (final code in PeriodRefusalCode.values) {
        final entry = PeriodRefusalCatalogue.forCode(code);
        expect(entry.messageTr, isNotEmpty);
        expect(entry.alternativeLabelTr, isNotEmpty);
        expect(entry.ruleId, isNotEmpty);
        expect(entry.messageTr, isNot(contains('Kasım')));
        expect(entry.messageTr, isNot(contains('2025')));
      }
      expect(
        PeriodRefusalCatalogue.resolve('RC-6: closed month')?.messageTr,
        'Bu ödeme kapalı bir aya ait. Ters kayıt ve bugünün tarihiyle yeni ödeme oluşturulabilir.',
      );
      expect(
        PeriodRefusalCatalogue.resolve(
          'RC-7: Reopen later billing periods first',
          month: 'Ekim',
          laterMonth: 'Kasım',
        )?.messageTr,
        "Ekim'i açmak için önce Kasım açılmalı. İkisini tek talepte isteyebilirsiniz.",
      );
      expect(
        PeriodRefusalCatalogue.resolve(
          'RC-2: closed month',
          period: 'Eylül 2026',
          month: 'Eylül',
        )?.messageTr,
        "Eylül 2026 kapalı. Gider açık aya, Eylül'e ait olarak kaydedilebilir.",
      );
      expect(
        PeriodRefusalCatalogue.resolve('RC-10: 2 checks', blockerCount: 2, checks: 'C2, C5')
            ?.messageTr,
        '2 engel var: C2, C5.',
      );
    });
  });

  group('AppStrings routes period refusals through the catalogue (FB-3)', () {
    test('every RC code shows catalogue Turkish text, never the backend English', () {
      for (final code in PeriodRefusalCode.values) {
        final expected = PeriodRefusalCatalogue.forCode(code).messageTr;
        expect(
          AppStrings.localizeBackendMessage('${code.code}: Some English backend detail'),
          expected,
        );
        expect(
          AppStrings.localizedErrorMessage('CONFLICT', fallback: '${code.code}: English detail'),
          expected,
        );
      }
    });
  });

  test('when a budget adoption is refused with RC-3 then the text asks to open '
      'the period', () {
    final text = AppStrings.localizeBackendMessage(
      'RC-3: Billing period 2026-12 is closed; open a period before posting '
      'the budget adjustments',
    );
    expect(text, contains('önce dönemi açın'));
    expect(text, isNot(contains('ek tahakkuk')));
  });
}
