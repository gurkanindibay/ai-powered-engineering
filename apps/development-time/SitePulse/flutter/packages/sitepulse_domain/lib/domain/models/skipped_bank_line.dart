/// A statement line that could not be imported, and why (shown to the manager).
class SkippedBankLine {
  final int lineNumber;
  final String reason;
  final String content;

  const SkippedBankLine({
    required this.lineNumber,
    required this.reason,
    required this.content,
  });
}
