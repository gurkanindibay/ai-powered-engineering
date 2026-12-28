/// Labels of the governance screens: the read-only decision book detail and the
/// closed month review trail. Kept out of [AppStrings], which is at its file-size budget.
class GovernanceStrings {
  const GovernanceStrings._();

  static const reviewResolvedBy = 'Çözen';
  static const reviewReviewedBy = 'İnceleyen';

  static const decisionAccepted = 'Kabul edildi';
  static const decisionRejected = 'Reddedildi';
  static const decisionRuleSimple = 'Basit çoğunluk';
  static const decisionRuleTwoThirds = 'Üçte iki';
  static const decisionRuleFourFifths = 'Beşte dört';
  static const decisionRuleUnanimous = 'Oy birliği';
  static const decisionRuleRecorded =
      'Karar defterinden kayıt (uygulamada oylanmadı)';
  static String decisionDecidedOn(String date) => 'Karar tarihi: $date';
  static String decisionFiscalYear(int year) => 'Mali yıl: $year';
  static const decisionNoFiscalYear =
      'Bu karar bir mali yılın yıl sonu onayı değildir.';
  static String decisionRule(String rule) => 'Karar kuralı: $rule';
  static String decisionVotes(int yes, int no) => 'Oylar: kabul $yes / ret $no';
  static String decisionMeeting(String detail) => 'Toplantı: $detail';
  static String decisionQuorum(
    int unitsPresent,
    int unitsTotal,
    int landSharePresent,
    int landShareTotal,
  ) =>
      'Yeter sayısı: bağımsız bölüm $unitsPresent / $unitsTotal · arsa payı $landSharePresent / $landShareTotal';
  static String decisionAttachment(String reference) => 'Ek belge: $reference';
}
