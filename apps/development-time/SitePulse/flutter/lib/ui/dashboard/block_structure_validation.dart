import 'package:decimal/decimal.dart';

/// Validates the values used to create a block and its units.
/// Returns the first message for the form, or null when the values are valid.
String? validateBlockStructure({
  required String blockName,
  required int startUnit,
  required int unitCount,
  required int totalFloors,
  required String houseType,
  Decimal? monthlyDues,
}) {
  if (blockName.trim().isEmpty) return 'Blok adı girin.';
  if (startUnit < 1) {
    return 'Başlangıç daire numarası 1 veya daha büyük olmalıdır.';
  }
  if (unitCount < 1 || unitCount > 500) {
    return 'Bir seferde 1 ile 500 arası daire eklenebilir.';
  }
  if (totalFloors < 1 || totalFloors > 100) {
    return 'Kat sayısı 1 ile 100 arasında olmalıdır.';
  }
  if (monthlyDues != null) {
    if (houseType.trim().isEmpty) {
      return 'Aidat tanımlamak için konut tipi girin.';
    }
    if (monthlyDues <= Decimal.zero) {
      return 'Aylık aidat sıfırdan büyük olmalıdır.';
    }
    if (monthlyDues.scale > 2) {
      return 'Aylık aidat en fazla 2 kuruş hanesi içerebilir.';
    }
  }
  return null;
}
