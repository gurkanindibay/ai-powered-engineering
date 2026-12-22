import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// Turkish wording of the fiscal year states and year close checks.
String fiscalYearStateLabel(String state) => switch (state) {
  'OPEN' => 'Açık',
  'CLOSING' => 'Yıl sonu kapanışı',
  'CLOSED' => 'Yıl kapandı',
  'AUDITED' => 'Denetlendi',
  'LOCKED' => 'Kilitli',
  _ => state,
};

String monthStateLabel(String? status) => switch (status) {
  null => 'Dönem yok',
  'DRAFT' => 'Taslak',
  'CLOSED' => 'Kapalı',
  'REOPENED' => 'Düzeltiliyor',
  'LOCKED' => 'Kilitli',
  _ => 'Açık',
};

(String passed, String failed) yearCheckWording(String checkId) =>
    switch (checkId) {
      'YC1' => (
        'Yılın bütün ayları kapalı.',
        'Yılın bütün ayları kapalı olmalı.',
      ),
      'YC2' => (
        'Bekleyen yeniden açma isteği yok.',
        'Bekleyen yeniden açma isteği olmamalı.',
      ),
      'YC3' => (
        'Yıl sonu banka bakiyeleri ekstre ile tutuyor.',
        'Yıl sonu banka bakiyeleri ekstre ile tutmalı.',
      ),
      'YC4' => (
        'Yedek akçe ve proje bakiyeleri defterle tutuyor.',
        'Yedek akçe ve proje bakiyeleri defterle tutmalı.',
      ),
      'YC5' => (
        'Her inceleme döneminin denetçi incelemesi tamamlandı.',
        'Her inceleme döneminin denetçi incelemesi tamamlanmalı.',
      ),
      'YC6' => (
        'Gelecek yılın işletme projesi hazır.',
        'Gelecek yılın işletme projesi hazır olmalı.',
      ),
      _ => ('Kontrol geçti.', 'Kontrol geçemedi.'),
    };

/// The wording of a year check by its result, with what it failed for.
String yearCheckText(CloseCheckResult check) => [
  check.status == 'PASSED'
      ? yearCheckWording(check.checkId).$1
      : yearCheckWording(check.checkId).$2,
  if (check.accounts.isNotEmpty)
    // A ledger difference holds commas of its own, so each gets a line.
    check.checkId == 'YC4'
        ? 'Farklar:\n${check.accounts.join('\n')}'
        : 'Hesaplar: ${check.accounts.join(', ')}',
].join('\n');
