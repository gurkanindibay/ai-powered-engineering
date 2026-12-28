import '../validation/turkish_fold.dart';

final _block = RegExp(r'\b([A-Z0-9]+)\s*blok\b', caseSensitive: false);
final _compact = RegExp(
  r'(?:^|\s)([A-Z])\s*[-/]\s*(\d{1,4})(?=\s|$|[.,;:])',
  caseSensitive: false,
);
final _unit = RegExp(
  r'\b(?:d[:\.\s-]*|daire[:\.\s-]*|no[:\.\s-]*)(\d+)\b',
  caseSensitive: false,
);

/// Extracts explicit block and unit hints from a bank transaction description.
({String? block, int? unitNo}) transactionUnitHint(String description) {
  final folded = foldSearchText(description);
  final block = _block.firstMatch(folded)?.group(1)?.toUpperCase();
  final unit = int.tryParse(_unit.firstMatch(folded)?.group(1) ?? '');
  if (block != null || unit != null) return (block: block, unitNo: unit);
  final compact = _compact.firstMatch(description);
  return (
    block: compact?.group(1)?.toUpperCase(),
    unitNo: int.tryParse(compact?.group(2) ?? ''),
  );
}
