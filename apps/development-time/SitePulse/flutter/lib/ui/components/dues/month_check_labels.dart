/// Passed and failed wording of each month close check, so a passed check
/// never reads as a failure.
(String passed, String failed) monthCheckWording(String id) => switch (id) {
  'C1' => ('Ay sona erdi.', 'Ayın son günü geçmeden dönem kapatılamaz.'),
  'C2' => (
    'Önceki dönemlerin tamamı kapalı.',
    'Önceki dönemlerin tamamı kapalı olmalı.',
  ),
  'C3' => (
    'Aktif dairelerin bu ayki tahakkukları tamam.',
    'Aktif dairelerin bu ayki tahakkukları tamamlanmalı.',
  ),
  'C4' => (
    'Önceki dönemlerde bekleyen yeniden açma isteği yok.',
    'Önceki dönemlerde bekleyen yeniden açma isteği olmamalı.',
  ),
  'C5' => (
    'Banka hareketleri eşleştirildi veya beklemeye alındı.',
    'Banka hareketleri eşleştirilmeli veya beklemeye alınmalı.',
  ),
  'C6' => ('Bu ayın ödemeleri dağıtıldı.', 'Bu ayın ödemeleri dağıtılmalı.'),
  'C7' => (
    'Bekleyen düzeltme veya feragat işlemi yok.',
    'Bekleyen düzeltme veya feragat işlemi var.',
  ),
  'C8' => ('Onay bekleyen gider yok.', 'Onay bekleyen gider var.'),
  'C9' => ('Açık itiraz yok.', 'Açık itiraz var.'),
  'C10' => ('Deneme mizanı dengede.', 'Deneme mizanı dengede değil.'),
  _ => ('Kontrol geçti.', 'Kontrol geçemedi.'),
};
