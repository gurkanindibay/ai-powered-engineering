/// Move-in date, tenant summary and read-only statement texts.
abstract final class OccupancyStrings {
  static const String moveInDateLabel = 'Taşınma Tarihi';
  static const String readOnlyStatementTitle = 'Salt okunur görünüm';
  static const String readOnlyStatementMessage =
      'Bu dairenin hesap hareketleri yalnızca okunur.';
  static String unitTenantName(String name) => 'Kiracı: $name';
  static String unitTenantSince(String date) => 'Taşınma tarihi: $date';
}
