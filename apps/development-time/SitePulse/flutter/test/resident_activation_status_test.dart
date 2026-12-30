import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/residents/activation_status.dart';

void main() {
  test(
    'missing tariff warning explains that tariff-based dues are not accrued',
    () {
      final message = registrationWarningMessage('DUES_TARIFF_MISSING');
      expect(message, contains('aidat tarifesi bulunamadı'));
      expect(message, contains('aidat tahakkuk ettirilmez'));
      expect(message, isNot(contains('1.400')));
    },
  );
}
