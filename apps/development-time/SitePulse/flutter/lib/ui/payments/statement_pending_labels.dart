/// Turkish label of a pending waiver or correction kind on a statement.
String statementPendingKindLabel(String kind) => switch (kind) {
  'PENALTY_WAIVER' => 'Gecikme muafiyeti',
  'PRINCIPAL_WRITE_OFF' => 'Ana para silme',
  'CANCEL' => 'İptal',
  'REISSUE' => 'Yeniden düzenleme',
  'SPLIT_REISSUE' => 'Günlere bölerek yeniden düzenle',
  'CREDIT_NOTE' => 'Alacak dekontu',
  'RESPONSIBILITY_TRANSFER' => 'Sorumluluk devri',
  _ => kind,
};
