import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:sitepulse/ui/components/dues/correction_guidance_sheet.dart';
import 'package:sitepulse_domain/domain/models/correction_guidance.dart';

void main() {
  group('Correction path guidance (CR-1..CR-7, EC-6, RC-5, UT-4)', () {
    // covers: SC-07-11-07
    test('CR-1..CR-7 unpaid closed-month debt offers only allowed paths', () {
      final ctx = ClosedDebtContext(
        periodClosed: true,
        fiscalYearLocked: false,
        hasOpenMonth: true,
        debtStatus: ClosedDebtStatus.overdue,
        paidTotal: Decimal.zero,
        unpaidLateFee: Decimal.fromInt(25),
        isOperationalDues: true,
      );

      final paths = allowedCorrectionPaths(ctx);
      expect(paths, contains(CorrectionPath.cr1DebtCorrection));
      expect(paths, contains(CorrectionPath.cr2WaiverOrWriteOff));
      expect(paths, contains(CorrectionPath.cr3ResponsibilityTransfer));
      expect(paths, contains(CorrectionPath.cr4SupplementaryCharge));
      expect(paths, isNot(contains(CorrectionPath.cr5PaymentReversal)));
      expect(paths, contains(CorrectionPath.cr6PeriodReopen));
      expect(paths, contains(CorrectionPath.ec6BulkTariffCorrection));
    });

    // covers: SC-07-11-07
    test('CR-5 paid debt omits CR-1/CR-2 and offers CR-5 payment reversal', () {
      final ctx = ClosedDebtContext(
        periodClosed: true,
        fiscalYearLocked: false,
        hasOpenMonth: true,
        debtStatus: ClosedDebtStatus.paid,
        paidTotal: Decimal.fromInt(1000),
        unpaidLateFee: Decimal.zero,
        isOperationalDues: true,
      );

      final paths = allowedCorrectionPaths(ctx);
      expect(paths, isNot(contains(CorrectionPath.cr1DebtCorrection)));
      expect(paths, isNot(contains(CorrectionPath.cr2WaiverOrWriteOff)));
      expect(paths, contains(CorrectionPath.cr3ResponsibilityTransfer));
      expect(paths, contains(CorrectionPath.cr5PaymentReversal));
    });

    // covers: SC-07-11-08
    test('CR-7 locked fiscal year omits CR-6 period reopen from allowed paths', () {
      final ctx = ClosedDebtContext(
        periodClosed: true,
        fiscalYearLocked: true,
        hasOpenMonth: true,
        debtStatus: ClosedDebtStatus.pending,
        paidTotal: Decimal.zero,
        unpaidLateFee: Decimal.zero,
        isOperationalDues: true,
      );

      final paths = allowedCorrectionPaths(ctx);
      expect(paths, isNot(contains(CorrectionPath.cr6PeriodReopen)));
      expect(paths, contains(CorrectionPath.cr1DebtCorrection));
    });

    // covers: SC-07-11-09
    test('UT-4 RC-5 move-out in closed month guides to CR-3 responsibility transfer', () {
      final refusal = PeriodRefusalCatalogue.forCode(
        PeriodRefusalCode.rc5,
        period: 'Kasım',
      );
      expect(refusal.code, PeriodRefusalCode.rc5);
      expect(refusal.messageTr, contains('Sorumluluk devri'));
      expect(refusal.alternativeLabelTr, contains('Sorumluluk devri'));
    });

    testWidgets(
      'CR-7 locked fiscal year hides CR-6 period reopen in CorrectionGuidanceSheet',
      (tester) async {
        final ctx = ClosedDebtContext(
          periodClosed: true,
          fiscalYearLocked: true,
          hasOpenMonth: true,
          debtStatus: ClosedDebtStatus.pending,
          paidTotal: Decimal.zero,
          unpaidLateFee: Decimal.zero,
          isOperationalDues: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CorrectionGuidanceSheet(
                periodName: '2026-11',
                debtContext: ctx,
              ),
            ),
          ),
        );

        expect(find.textContaining('Mali yıl kilitli'), findsOneWidget);
        expect(find.text('Alacak dekontu veya iptal-yeniden düzenleme'), findsOneWidget);
        expect(find.textContaining('CR-'), findsNothing);
        expect(find.textContaining('Dönemi yeniden aç'), findsNothing);
      },
    );
  });
}
