/// Lower-cases [text] and folds Turkish letters to ASCII, like the backend's
/// `fold_turkish`: "Çınar" and "ÇINAR" both become "cinar".
String foldTurkish(String text) => text
    .replaceAll('İ', 'i')
    .toLowerCase()
    .replaceAll('\u0307', '')
    .replaceAll('ı', 'i')
    .replaceAll('ş', 's')
    .replaceAll('ğ', 'g')
    .replaceAll('ü', 'u')
    .replaceAll('ö', 'o')
    .replaceAll('ç', 'c');

final _searchSeparators = RegExp(r'[^a-z0-9]+');

/// Folds punctuation and Turkish letters for whole-word name comparisons.
String foldSearchText(String text) =>
    foldTurkish(text).replaceAll(_searchSeparators, ' ').trim();

/// Matches a complete name or alias without matching inside another word.
bool containsFoldedName(String text, String name) {
  final key = foldSearchText(name);
  return key.length >= 3 && ' ${foldSearchText(text)} '.contains(' $key ');
}
