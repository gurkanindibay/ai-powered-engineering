final RegExp _blockWordReg = RegExp(r'BLOK|BLOCK', caseSensitive: false);
final RegExp _blockSepReg = RegExp(r'[\s\-_]');

/// Normalizes a block label (e.g. "A Blok", "a-block", "A") for comparison.
String cleanBlockLabel(String? block) {
  if (block == null) return '';
  return block
      .toUpperCase()
      .replaceAll(_blockWordReg, '')
      .replaceAll(_blockSepReg, '')
      .trim();
}

/// Returns true when two block labels refer to the same non-empty block.
bool isSameBlockLabel(String? b1, String? b2) {
  final c1 = cleanBlockLabel(b1);
  final c2 = cleanBlockLabel(b2);
  if (c1.isEmpty || c2.isEmpty) return false;
  return c1 == c2;
}
