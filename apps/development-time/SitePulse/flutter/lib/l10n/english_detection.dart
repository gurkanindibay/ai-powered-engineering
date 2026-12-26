/// Tells an English server or runtime message apart from Turkish text.
library;

final _turkishLetters = RegExp('[çğışöüÇĞİŞÖÜ]');
final _englishSentence = RegExp(
  r'\b(the|is|are|not|must|cannot|be|been|already|invalid|failed)\b',
  caseSensitive: false,
);
// Words that are not also Turkish: Turkish text must never match.
final _englishWords = RegExp(
  r'\b(of|to|for|no|only|can|and|with|found|missing|required|unknown|exists|'
  r'does|may|has|have|denied|unavailable|offline|timeout|forbidden|'
  r'unauthorized|conflict|violates|refused|unable|error|request)\b|'
  r'Exception\b|Error\b',
  caseSensitive: false,
);

bool readsAsEnglish(String message) =>
    _englishSentence.hasMatch(message) ||
    (!_turkishLetters.hasMatch(message) && _englishWords.hasMatch(message));
