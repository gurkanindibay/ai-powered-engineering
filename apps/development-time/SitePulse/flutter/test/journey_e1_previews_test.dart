import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/presubmit_strings.dart';
import 'package:sitepulse/ui/components/dues/dues_accrual_dialog.dart';
import 'package:sitepulse/ui/features/dues_governance/views/correction_impact.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';

void main() {
  HomeOwnerItem unit(int no, String amount) => HomeOwnerItem(
    unitId: '$no',
    siteId: '1',
    block: 'A',
    unitNo: no,
    floor: 1,
    ownerFullName: 'Malik $no',
    email: '',
    phone: '',
    landShare: '1/2',
    monthlyDues: Decimal.parse(amount),
    isResident: true,
    mustChangePassword: false,
    createdAt: DateTime(2026),
  );

  // covers: SC-07-07-15
  test('a second accrual previews only the flats not billed yet', () {
    final text = accrualTariffSummary(
      [
        unit(1, '1750.75').copyWith(block: 'A Blok'),
        unit(2, '1250.50').copyWith(block: 'A Blok'),
      ],
      const [],
      null,
      monthFlats: [
        FlatPaymentStatus(
          id: '1',
          block: 'A',
          unitNo: 1,
          residentName: '',
          amountDue: Decimal.parse('1750.75'),
          billedAmount: Decimal.parse('1750.75'),
          daysOverdue: 0,
          isPaid: false,
        ),
      ],
    );

    expect(text, contains('Tahmini toplam: ₺1.250,50'));
    expect(text, isNot(contains('4.251,75')));
  });

  // covers: SC-07-13-06
  test('a cancellation preview names the advance and the cancelled fee', () {
    final text = correctionImpactText(
      kind: AccrualCorrectionKind.cancel,
      before: Decimal.parse('760.92'),
      entered: null,
      sharesTotal: null,
      paid: Decimal.parse('500'),
      lateFee: Decimal.parse('26.91'),
    );

    expect(text, contains('Avansa aktarılacak: ₺500,00'));
    expect(text, contains('İptal edilecek gecikme tazminatı: ₺26,91'));
  });

  // covers: SC-07-07-15
  test('a partly billed month without its flats shows no total', () {
    final text = accrualTariffSummary(
      [unit(1, '1750.75')],
      const [],
      DuesPeriodItem(
        id: 'p',
        siteId: '1',
        periodName: '2026-11',
        dueDate: DateTime(2026, 11, 15),
        status: 'ACTIVE',
        totalUnitsCount: 2,
        accruedUnitsCount: 1,
      ),
    );

    expect(text, isNot(contains('Tahmini toplam')));
  });

  // covers: SC-07-13-06
  test('a preview keeps the late fee that was already paid', () {
    // 1.260,92 principal, 26,91 late fee, 500,00 paid: fee first, then principal.
    final item = StatementOpenItem.fromJson({
      'due_id': '1',
      'principal_amount': '1260.92',
      'principal_outstanding': '787.83',
      'penalty_outstanding': '0',
      'total_outstanding': '787.83',
      'paid_total': '500.00',
      'charged_penalty': '26.91',
    });
    final text = correctionImpactText(
      kind: AccrualCorrectionKind.cancel,
      before: item.principalOutstanding,
      entered: null,
      sharesTotal: null,
      paid: item.paidTotal,
      lateFee: item.chargedPenalty,
    );

    expect(text, contains('Avansa aktarılacak: ₺500,00'));
    expect(text, contains('İptal edilecek gecikme tazminatı: ₺26,91'));
  });

  // covers: SC-07-13-06
  test('a credit note also returns the late fee paid above the scaled one', () {
    // 1.000 principal, 50 late fee fully paid; crediting 500 halves the fee.
    final text = correctionImpactText(
      kind: AccrualCorrectionKind.creditNote,
      before: Decimal.parse('1000.00'),
      entered: Decimal.parse('500.00'),
      sharesTotal: null,
      creditLimit: Decimal.parse('1000.00'),
      lateFee: Decimal.parse('50.00'),
      paidPenalty: Decimal.parse('50.00'),
    );

    expect(text, contains('Avansa aktarılacak: ₺25,00'));
  });

  // covers: SC-07-07-16
  test('the sale split states the seller late fee and total', () {
    final text = PresubmitStrings.transferSplitAmounts(
      oldOwnerDays: 18,
      oldOwnerAmount: '₺900,00',
      newOwnerDays: 12,
      newOwnerAmount: '₺600,00',
      totalAmount: '₺1.500,00',
      oldOwnerFee: '₺13,50',
      oldOwnerTotal: '₺913,50',
    );

    expect(text, contains('₺900,00 + ₺13,50 gecikme tazminatı = ₺913,50 borç'));
  });
}

