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
