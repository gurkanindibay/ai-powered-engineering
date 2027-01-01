/// Texts that keep a tenant's debt the owner is jointly liable for (KMK 22)
/// apart from the owner's own debt.
abstract final class JointLiabilityStrings {
  static String onlyDebt(String amount) =>
      'Kişisel borç yok. Kiracının $amount borcu kat malikinden de istenebilir.';
  static const excludedFromTotal =
      'Müşterek sorumluluk tutarı bu toplama dahil değildir.';
  static String allFlats(String amount) =>
      'Ayrıca $amount müşterek borç var; bu toplama dahil değildir.';
  static String flatDebt(String amount) => '$amount müşterek borç';
  static const onlyBadge = 'Yalnızca müşterek borç var';
  static const onlyGuidance =
      'Adınıza açık borç yok. Kiracınızın ödemediği tutar kat maliki olarak sizden de istenebilir (KMK 22). Hesap ekstresinden ödeyebilirsiniz.';
  static const ownerExplanation =
      'Kiracınızın ödemediği bu borçtan kat maliki olarak siz de sorumlusunuz (KMK 22).';
  static const tenantExplanation =
      'Bu borçtan kat maliki de müşterek sorumludur; ödenmezse kat malikinden de istenir (KMK 22).';
}
