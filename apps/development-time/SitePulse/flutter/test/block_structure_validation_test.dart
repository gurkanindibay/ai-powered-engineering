import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/dashboard/block_structure_validation.dart';

void main() {
  String? validate({
    String name = 'A',
    int start = 1,
    int count = 1,
    int floors = 1,
    String type = '',
    Decimal? dues,
  }) => validateBlockStructure(
    blockName: name,
    startUnit: start,
    unitCount: count,
    totalFloors: floors,
    houseType: type,
    monthlyDues: dues,
  );

  test('accepts boundary values and optional dues', () {
    expect(validate(), isNull);
    expect(
      validate(
        count: 500,
        floors: 100,
        type: 'Flat',
        dues: Decimal.parse('12.34'),
      ),
      isNull,
    );
  });

  test('reports the first invalid field in form order', () {
    expect(validate(name: ' ', start: 0), 'Blok adı girin.');
    expect(
      validate(start: 0),
      'Başlangıç daire numarası 1 veya daha büyük olmalıdır.',
    );
    for (final count in [0, 501]) {
      expect(
        validate(count: count),
        'Bir seferde 1 ile 500 arası daire eklenebilir.',
      );
    }
    for (final floors in [0, 101]) {
      expect(
        validate(floors: floors),
        'Kat sayısı 1 ile 100 arasında olmalıdır.',
      );
    }
  });

  test(
    'requires a house type and a positive amount with at most two decimals',
    () {
      expect(
        validate(dues: Decimal.one),
        'Aidat tanımlamak için konut tipi girin.',
      );
      expect(
        validate(type: '  ', dues: Decimal.one),
        'Aidat tanımlamak için konut tipi girin.',
      );
      expect(
        validate(type: 'Flat', dues: Decimal.zero),
        'Aylık aidat sıfırdan büyük olmalıdır.',
      );
      expect(
        validate(type: 'Flat', dues: Decimal.parse('1.234')),
        'Aylık aidat en fazla 2 kuruş hanesi içerebilir.',
      );
    },
  );
}
