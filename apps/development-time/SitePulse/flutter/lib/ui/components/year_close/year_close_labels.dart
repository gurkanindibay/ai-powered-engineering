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
  'REOPENED' => 'Yeniden açıldı',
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
