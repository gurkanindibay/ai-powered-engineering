/// Why an opening balance entry or correction was refused (#1739), keyed by the
/// server's wording in lower case.
const openingRefusals = <String, String>{
  'a flat and debtor cannot have both a debt and a credit':
      'Aynı daire ve borçlu için hem devir borcu hem de alacak olamaz.',
  'the debt was already removed; to bring it back, add it as a missed debt': 'Bu borç daha önce kaldırılmış. Geri getirmek için unutulan devir borcu olarak ekleyin.',
  'confirm the opening balances first': 'Önce açılış bakiyelerini onaylayın.',
  'the correction changes nothing': 'Düzeltme hiçbir şeyi değiştirmiyor.',
  'the reason needs 5 to 500 characters':
      'Gerekçe 5 ile 500 karakter arasında olmalıdır.',
  'a debt needs its original month and due date':
      'Borcun ayını ve vade tarihini seçin.',
  'amounts must be zero or more with at most two decimals':
      'Tutarlar sıfır veya daha büyük, en çok iki ondalıklı olmalıdır.',
  'the reserve fund cannot exceed the cash and bank money':
      'Yedek akçe, kasa ve banka toplamını aşamaz.',
  'a debt line needs a principal or a late fee, and a credit line an amount':
      'Borç için anapara veya gecikme tazminatı, alacak için tutar girin.',
  'the original due date must be before the opening date':
      'Vade tarihi açılış tarihinden önce olmalıdır.',
  'the original month must be before the opening date':
      'Borcun ayı açılış tarihinden önce olmalıdır.',
  'a debt cannot be reduced below what has already been paid on it':
      'Borç, ödenmiş tutarın altına düşürülemez.',
  'the credit cannot be reduced below what has already been used':
      'Alacak, kullanılmış tutarın altına düşürülemez.',
  'save the opening balances first': 'Önce açılış bakiyelerini kaydedin.',
  'a debt line needs its original month, due date and liable person':
      'Borç satırı için ay, vade tarihi ve sorumlu kişi gerekir.',
};
