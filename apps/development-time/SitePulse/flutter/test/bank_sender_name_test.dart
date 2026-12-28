@Tags(['finance', 'core'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_data/data/services/bank_file_parser.dart';

void main() {
  // covers: SC-09-10-08
  test('the sender is read from the description when no sender field exists', () {
    final rows = BankFileParser.parseText(
      'AHMET YILMAZ ₺2.000,00\nMEHMET OZTEKIN DAIRE 3 ₺1.500,00',
    );
    expect(rows.map((r) => r.senderName), ['AHMET YILMAZ', 'MEHMET OZTEKIN']);
  });

  test('a description that names nobody yields no sender', () {
    expect(BankFileParser.senderOf('A BLOK D:14 EYLUL AIDAT'), isNull);
    expect(BankFileParser.senderOf('Bilinmeyen Aciklama'), isNull);
    expect(
      BankFileParser.senderOf('HAVALE - AHMET YILMAZ A BLOK D:14'),
      'AHMET YILMAZ',
    );
  });

  test('a unit designation ends the explicit sender field', () {
    for (final description in [
      'HAVALE - Gönderen: SELİN DEMİR D:2',
      'HAVALE - Gönderen: SELİN DEMİR A D:2 aidat',
      'HAVALE - Gönderen: SELİN DEMİR Daire 2',
      'HAVALE - Gönderen: SELİN DEMİR, Alıcı: Yönetim',
    ]) {
      expect(BankFileParser.senderOf(description), 'SELİN DEMİR');
    }
  });
}
