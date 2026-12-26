import 'dart:convert';

/// Whether a lower-cased server message refuses an e-mail address as taken.
bool namesTakenEmail(String normalized) =>
    normalized.contains('an account with this email address already exists') ||
    normalized.contains(
      'this email address cannot be used for a new account',
    ) ||
    normalized.contains('email_already_exists') ||
    normalized.contains('email_not_available') ||
    normalized.contains('uq_users_active_email_lower') ||
    normalized.contains('uq_users_email_lower') ||
    normalized.contains('users_email_key') ||
    normalized.contains('uq_persons_site_email');

/// The refusal code of a taken e-mail address, or null for any other refusal.
/// Some refusals carry only a generic `CONFLICT` code or plain text, so the
/// server's own message is read too; the localized wording never is.
String? emailTakenCode(String body) {
  var code = '';
  var message = body;
  try {
    final decoded = jsonDecode(body);
    final error = decoded is Map<String, dynamic> ? decoded['error'] : null;
    if (error is Map<String, dynamic>) {
      code = '${error['code']}';
      message = '${error['message']}';
    }
  } on FormatException {
    // Plain text body: the message is the body itself.
  }
  if (code == 'EMAIL_ALREADY_EXISTS' || code == 'EMAIL_NOT_AVAILABLE') {
    return code;
  }
  return namesTakenEmail(message.toLowerCase()) ? 'EMAIL_ALREADY_EXISTS' : null;
}
