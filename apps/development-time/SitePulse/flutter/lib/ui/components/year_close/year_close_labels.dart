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
  'DRAFT' => '—',
  'CLOSED' => 'Kapalı',
  'REOPENED' => 'Düzeltiliyor',
  'LOCKED' => 'Kilitli',
  _ => 'Açık',
};

String yearCheckLabel(String checkId) => switch (checkId) {
  'YC1' => 'Yılın bütün ayları kapalı olmalı.',
  'YC2' => 'Bekleyen yeniden açma isteği olmamalı.',
  'YC3' => 'Yıl sonu banka bakiyeleri ekstre ile tutmalı.',
  'YC4' => 'Yedek akçe ve proje bakiyeleri defterle tutmalı.',
  'YC5' => 'Her inceleme döneminin denetçi incelemesi tamamlanmalı.',
  'YC6' => 'Gelecek yılın işletme projesi taslağı hazır olmalı.',
  _ => checkId,
};

/// The label of a year check, with what it failed for.
String yearCheckText(CloseCheckResult check) => [
  yearCheckLabel(check.checkId),
  if (check.accounts.isNotEmpty)
    // A ledger difference holds commas of its own, so each gets a line.
    check.checkId == 'YC4'
        ? 'Farklar:\n${check.accounts.join('\n')}'
        : 'Hesaplar: ${check.accounts.join(', ')}',
].join('\n');
