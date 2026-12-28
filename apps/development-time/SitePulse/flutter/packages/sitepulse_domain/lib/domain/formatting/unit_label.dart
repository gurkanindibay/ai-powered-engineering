/// Block names may already contain the word "Blok" ("A Blok"); it is appended
/// only when missing, so a label never reads "A Blok Blok".
String blockLabel(String block) {
  final name = block.trim();
  return name.toLowerCase().contains('blok') ? name : '$name Blok'.trim();
}

/// The unit as residents and managers read it: `A Blok D:1`.
String unitLabel(String block, Object unitNo) =>
    '${blockLabel(block)} D:$unitNo';

/// Assigns a 1-based floor number for unit [index] in a batch of [unitCount]
/// units across [totalFloors] floors.
int assignBatchUnitFloor(int index, int unitCount, int totalFloors) {
  final floors = totalFloors < 1 ? 1 : totalFloors;
  final count = unitCount < 1 ? 1 : unitCount;
  final idx = index.clamp(0, count - 1);
  final base = count ~/ floors;
  final remainder = count % floors;
  final cutoff = remainder * (base + 1);
  if (idx < cutoff) return idx ~/ (base + 1) + 1;
  return remainder + (idx - cutoff) ~/ base + 1;
}
