import 'package:decimal/decimal.dart';

/// Allowed correction paths for a debt in a closed billing period (CR-1..CR-7, EC-6).
enum CorrectionPath {
  cr1DebtCorrection,
  cr2WaiverOrWriteOff,
  cr3ResponsibilityTransfer,
  cr4SupplementaryCharge,
  cr5PaymentReversal,
  cr6PeriodReopen,
  ec6BulkTariffCorrection,
}

/// Status of a liability in a closed billing period.
enum ClosedDebtStatus { pending, overdue, paid, cancelled }

/// Context of a closed-month debt used to compute only the allowed correction paths.
class ClosedDebtContext {
  const ClosedDebtContext({
    required this.periodClosed,
    required this.fiscalYearLocked,
    required this.hasOpenMonth,
    required this.debtStatus,
    required this.paidTotal,
    required this.unpaidLateFee,
    required this.isOperationalDues,
  });

  final bool periodClosed;
  final bool fiscalYearLocked;
  final bool hasOpenMonth;
  final ClosedDebtStatus debtStatus;
  final Decimal paidTotal;
  final Decimal unpaidLateFee;
  final bool isOperationalDues;
}

/// Returns only the correction paths allowed for [ctx] (CR-1..CR-7, EC-6).
List<CorrectionPath> allowedCorrectionPaths(ClosedDebtContext ctx) {
  if (!ctx.periodClosed) {
    return const [];
  }
  final paths = <CorrectionPath>[];
  final notCancelled = ctx.debtStatus != ClosedDebtStatus.cancelled;
  final notPaid = ctx.debtStatus != ClosedDebtStatus.paid;

  if (notCancelled && notPaid) {
    paths.add(CorrectionPath.cr1DebtCorrection);
  }
  if (notCancelled &&
      notPaid &&
      (ctx.unpaidLateFee > Decimal.zero ||
          ctx.debtStatus == ClosedDebtStatus.pending ||
          ctx.debtStatus == ClosedDebtStatus.overdue)) {
    paths.add(CorrectionPath.cr2WaiverOrWriteOff);
  }
  if (notCancelled && ctx.hasOpenMonth) {
    paths.add(CorrectionPath.cr3ResponsibilityTransfer);
  }
  if (ctx.hasOpenMonth) {
    paths.add(CorrectionPath.cr4SupplementaryCharge);
  }
  if (ctx.paidTotal > Decimal.zero) {
    paths.add(CorrectionPath.cr5PaymentReversal);
  }
  // CR-7: In a LOCKED fiscal year, period reopen (CR-6) is not allowed.
  if (!ctx.fiscalYearLocked) {
    paths.add(CorrectionPath.cr6PeriodReopen);
  }
  if (ctx.isOperationalDues && notCancelled && ctx.hasOpenMonth) {
    paths.add(CorrectionPath.ec6BulkTariffCorrection);
  }
  return List.unmodifiable(paths);
}

/// User-facing Turkish description and approval metadata for a [CorrectionPath].
class CorrectionPathDescriptor {
  const CorrectionPathDescriptor({
    required this.path,
    required this.ruleCode,
    required this.titleTr,
    required this.descriptionTr,
    required this.approvalBadgeTr,
  });

  final CorrectionPath path;
  final String ruleCode;
  final String titleTr;
  final String descriptionTr;
  final String approvalBadgeTr;

  static CorrectionPathDescriptor describe(CorrectionPath path) =>
      switch (path) {
        CorrectionPath.cr1DebtCorrection => const CorrectionPathDescriptor(
          path: CorrectionPath.cr1DebtCorrection,
          ruleCode: 'CR-1',
          titleTr: 'Alacak dekontu veya iptal-yeniden düzenleme',
          descriptionTr:
              'Tek bir borç tutarı, kişi veya gider türü hatalıysa açık ayda düzeltme kaydı oluşturur.',
          approvalBadgeTr: 'Dört göz onayı',
        ),
        CorrectionPath.cr2WaiverOrWriteOff => const CorrectionPathDescriptor(
          path: CorrectionPath.cr2WaiverOrWriteOff,
          ruleCode: 'CR-2',
          titleTr: 'Gecikme affı veya terkin',
          descriptionTr:
              'Gecikme zammı affı ya da borç terkini bugünün tarihiyle açık aya işlenir.',
          approvalBadgeTr: 'Dört göz onayı',
        ),
        CorrectionPath.cr3ResponsibilityTransfer =>
          const CorrectionPathDescriptor(
            path: CorrectionPath.cr3ResponsibilityTransfer,
            ruleCode: 'CR-3',
            titleTr: 'Sorumluluk devri',
            descriptionTr:
                'Geçmiş tarihli taşınma veya satış sonrası borç günlerini doğru kişiye aktarır.',
            approvalBadgeTr: 'Dört göz onayı',
          ),
        CorrectionPath.cr4SupplementaryCharge => const CorrectionPathDescriptor(
          path: CorrectionPath.cr4SupplementaryCharge,
          ruleCode: 'CR-4',
          titleTr: 'Açık ayda ek tahakkuk',
          descriptionTr:
              'Hiç tahakkuk ettirilmemiş günler için kapalı aya bağlı ek borç ekler.',
          approvalBadgeTr: 'Otomatik',
        ),
        CorrectionPath.cr5PaymentReversal => const CorrectionPathDescriptor(
          path: CorrectionPath.cr5PaymentReversal,
          ruleCode: 'CR-5',
          titleTr: 'Ödeme ters kaydı ve yeni ödeme',
          descriptionTr:
              'Yanlış borca işlenen ödemeyi ters kayıtla alır ve bugünün tarihiyle yeniden dağıtır.',
          approvalBadgeTr: 'Dört göz onayı',
        ),
        CorrectionPath.cr6PeriodReopen => const CorrectionPathDescriptor(
          path: CorrectionPath.cr6PeriodReopen,
          ruleCode: 'CR-6',
          titleTr: 'Dönemi yeniden aç, düzelt ve kapat',
          descriptionTr:
              'Yayınlanan raporun kendisi yenilenecekse denetçi bildirimiyle dönem yeniden açılır.',
          approvalBadgeTr: 'Denetçi / ikinci yönetici',
        ),
        CorrectionPath.ec6BulkTariffCorrection =>
          const CorrectionPathDescriptor(
            path: CorrectionPath.ec6BulkTariffCorrection,
            ruleCode: 'EC-6',
            titleTr: 'Toplu tarife düzeltmesi',
            descriptionTr:
                'Yanlış tarife uygulanan tüm kapalı ay borçları için açık ayda toplu düzeltme talebi açar.',
            approvalBadgeTr: 'Dört göz onayı',
          ),
      };
}

/// Where a path without an in-app action on the correction screen is carried
/// out; null for the paths that open their own form.
String? correctionLocationTr(CorrectionPath path, {required bool accountant}) =>
    switch (path) {
      CorrectionPath.cr1DebtCorrection ||
      CorrectionPath.cr3ResponsibilityTransfer => null,
      CorrectionPath.cr2WaiverOrWriteOff =>
        'Finans Masası > Tahsilat > “Yeni vazgeçme veya silme talebi” ile yapılır.',
      CorrectionPath.cr4SupplementaryCharge =>
        'Taşınma veya devir kaydı girildiğinde sistem kendiliğinden ekler.',
      CorrectionPath.cr5PaymentReversal =>
        accountant
            ? 'Makbuzu site yöneticisi Finans Masası > Tahsilat bölümünden iptal eder.'
            : 'Finans Masası > Tahsilat bölümünden makbuzu iptal edin.',
      CorrectionPath.cr6PeriodReopen =>
        accountant
            ? 'Bu ayın ekranındaki “Yeniden açma iste” düğmesiyle istenir.'
            : 'Aidat dönemleri ekranında bu ay için “Yeniden açma iste” ile istenir.',
      CorrectionPath.ec6BulkTariffCorrection =>
        accountant ? 'Toplu tarife düzeltmesini site yöneticisi başlatır.' : null,
    };
