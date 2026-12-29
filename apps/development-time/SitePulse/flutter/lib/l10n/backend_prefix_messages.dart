import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';

/// Turkish wording of the server messages that are recognised by their start,
/// or `null` when [normalized] (lower case) is none of them.
String? localizePrefixedBackendMessage(String normalized) {
  final creditLimit = RegExp(
    r'^a credit note must be below the principal of ₺([0-9]+(\.[0-9]+)?)',
  ).firstMatch(normalized);
  if (creditLimit != null) {
    final principal = formatTry(Decimal.parse(creditLimit[1]!));
    return 'Alacak dekontu anaparadan ($principal) düşük olmalıdır; '
        'tamamı için borcu iptal edin.';
  }
  if (normalized.startsWith('client id and client secret are required')) {
    return 'Bağlantı henüz yapılandırılmadı. Önce “Bağlantıyı yapılandır” ile istemci bilgilerini girin.';
  }
  return null;
}
