import 'payments_phase3_models.dart';

/// Display and identity-matching helpers for [PeriodReopenRequest].
extension PeriodReopenRequestPresentation on PeriodReopenRequest {
  /// Clean requester label for UI display without internal `user:<id>` prefixes.
  String get displayRequestedBy {
    var label = requestedBy
        .trim()
        .replaceFirst(RegExp(r'^user:\d+\s*', caseSensitive: false), '')
        .trim();
    if (label.startsWith('<') && label.endsWith('>') && label.length >= 2) {
      label = label.substring(1, label.length - 1).trim();
    }
    return label.isEmpty ? 'Site yöneticisi' : label;
  }

  /// Whether this reopen request was submitted by [userId] or [email].
  bool isRequestedBy({String? userId, String? email}) {
    final raw = requestedBy.trim();
    final trimmedId = userId?.trim();
    if (trimmedId != null &&
        trimmedId.isNotEmpty &&
        RegExp(
          '^user:${RegExp.escape(trimmedId)}(?:\\s|\$)',
          caseSensitive: false,
        ).hasMatch(raw)) {
      return true;
    }
    final normalizedEmail = email?.trim().toLowerCase();
    if (normalizedEmail != null && normalizedEmail.isNotEmpty) {
      if (displayRequestedBy.toLowerCase() == normalizedEmail) {
        return true;
      }
      for (final token in raw.split(RegExp(r'[\s<>]+'))) {
        if (token.toLowerCase() == normalizedEmail) {
          return true;
        }
      }
    }
    return false;
  }
}
