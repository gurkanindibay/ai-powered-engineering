/// Block names may already contain the word "Blok" ("A Blok"); it is appended
/// only when missing, so a label never reads "A Blok Blok".
String blockLabel(String block) {
  final name = block.trim();
  return name.toLowerCase().contains('blok') ? name : '$name Blok'.trim();
}

/// The unit as residents and managers read it: `A Blok D:1`.
String unitLabel(String block, Object unitNo) =>
    '${blockLabel(block)} D:$unitNo';
