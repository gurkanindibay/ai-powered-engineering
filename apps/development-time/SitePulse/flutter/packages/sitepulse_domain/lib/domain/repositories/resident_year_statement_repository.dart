import '../models/resident_year_statement.dart';

/// The resident's own year-end statements of one unit (#1813).
abstract interface class ResidentYearStatementRepository {
  Future<List<ResidentYearStatement>> yearStatements(String unitId);

  Future<List<int>> yearStatementPdf(String unitId, int fiscalYear);
}
