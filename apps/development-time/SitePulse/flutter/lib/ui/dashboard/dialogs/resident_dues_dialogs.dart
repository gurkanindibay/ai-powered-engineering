import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import '../../components/payment_checkout_dialog.dart';
import '../../design_system/sp_feedback.dart';
import '../dashboard_controller.dart';
import '../outstanding_dues.dart';
import '../../components/sp_effective_date_field.dart';

void showPaymentDialog(
  BuildContext context,
  DashboardController controller,
  DuesLiability dues, {
  CheckoutPaymentMethod initialMethod = CheckoutPaymentMethod.card,
}) {
  Decimal? monthlyDue;
  DateTime? nextAccrualMonth;
  final activeUnitId = controller.activeUnit.id;
  final monthlyCandidates =
      controller.duesList
          .where(
            (d) =>
                (activeUnitId.isEmpty || d.unitId == activeUnitId) &&
                d.expenseType == ExpenseType.operationalDues &&
                !d.period.contains(': Taksit ') &&
                d.principalAmount > Decimal.zero,
          )
          .toList()
        ..sort((a, b) => b.dueDate.compareTo(a.dueDate));
  if (monthlyCandidates.isNotEmpty) {
    final latest = monthlyCandidates.first;
    monthlyDue = latest.principalAmount;
    nextAccrualMonth = DateTime(latest.dueDate.year, latest.dueDate.month + 1);
  }
  final openItems =
      controller.duesList
          .where(
            (d) =>
                (activeUnitId.isEmpty || d.unitId == activeUnitId) &&
                d.status != DebtStatus.paid &&
                d.totalAmount > Decimal.zero,
          )
          .toList()
        ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
  AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => PaymentCheckoutDialog(
      dues: dues,
      openItems: openItems,
      siteName: controller.activeUnit.siteName,
      unitDesc: controller.activeUnit.displayLabel,
      virtualIban: controller.activeUnit.virtualIban ?? '',
      initialMethod: initialMethod,
      unitId: controller.activeUnit.id,
      paysTenantLiability: paysJointTenantLiability(
        isOwner: controller.userSession.role == UserRole.homeOwner,
        dues: dues,
        jointlyLiableTotal: controller.activeUnit.jointlyLiableTotal,
      ),
      monthlyDue: monthlyDue,
      nextAccrualMonth: nextAccrualMonth,
      existingAdvanceBalance: controller.activeUnit.advancePayment,
      onCardPaymentCaptured: (intent) {
        // The provider's capture already issued the receipt; reload the balances.
        controller.fetchResidentDashboard();
        final paidAmount = intent.amount;
        final snackMsg =
            paidAmount > dues.totalAmount && dues.totalAmount > Decimal.zero
            ? '${formatTry(paidAmount)} tutarındaki kart ödemeniz alındı! Borcunuz kapatıldı, ${formatTry((paidAmount - dues.totalAmount))} avans bakiyenize aktarıldı.'
            : (paidAmount < dues.totalAmount
                  ? '${formatTry(paidAmount)} tutarındaki kısmi ödemeniz alındı. Kalan borç: ${formatTry((dues.totalAmount - paidAmount))}'
                  : (dues.totalAmount <= Decimal.zero
                        ? '${formatTry(paidAmount)} tutarı avans bakiyenize başarıyla aktarıldı.'
                        : '${formatTry(paidAmount)} tutarındaki kart ödemeniz başarıyla alındı! Borcunuz kapatıldı.'));
        SpToast.success(context, snackMsg);
      },
    ),
  );
}

void showDuesDetailDialog(
  BuildContext context,
  DashboardController controller,
  DuesLiability dues,
) {
  final advPayment = controller.activeUnit.advancePayment ?? Decimal.zero;
  final totalDebt = dues.totalAmount;
  final hasDebt = totalDebt > Decimal.zero;
  final duesList = controller.duesList;
  final unitDesc = controller.activeUnit.displayLabel;
  final detailSubtitle = unitDesc.isEmpty
      ? controller.activeUnit.siteName
      : '${controller.activeUnit.siteName} • $unitDesc';

  if (!hasDebt) {
    AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => AppFullscreenPage(
        title: 'Hesap & Bakiye Özeti',
        subtitle: detailSubtitle,
        icon: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.accentGreen.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.account_balance_wallet_outlined,
            color: AppColors.accentGreen,
            size: 20,
          ),
        ),
        bottomBar: AppFullscreenPage.buildBottomBar(
          context: ctx,
          children: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.successFill,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                AppStrings.close,
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Borç Durum Banner
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.accentGreen.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.accentGreen.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.accentGreen.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_circle_outline,
                      color: AppColors.accentGreen,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Borç Durumu: Güncel',
                          style: TextStyle(
                            color: AppColors.successText(context),
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Dairenize ait vadesi geçmiş veya bekleyen herhangi bir aidat borcu bulunmamaktadır.',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 2. Avans Bakiye Kartı
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.surface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          'Mevcut Avans Bakiyesi (Alacak)',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accentGreen.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Kullanıma Hazır',
                          style: TextStyle(
                            color: AppColors.successText(context),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '+${formatTry(advPayment)}',
                    style: TextStyle(
                      color: AppColors.successText(context),
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.card(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border(context)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          SpIcons.info,
                          size: 18,
                          color: AppColors.accentCyan,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Avans bakiyeniz, gelecek aylarda yeni aidatlar tahakkuk ettiğinde (ör. ay başında) otomatik olarak borçtan mahsup edilir. Herhangi bir ek işlem yapmanıza gerek kalmaz.',
                            style: TextStyle(
                              color: AppColors.textPrimary(context),
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 3. Dönemsel Aidat Durumu
            Text(
              'DÖNEMSEL AİDAT DURUMU',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: AppColors.surface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Column(
                children: duesList.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final d = entry.value;
                  final isPaid =
                      d.status == DebtStatus.paid ||
                      d.totalAmount <= Decimal.zero;
                  final paidFee = isPaid
                      ? d.paidPenalty ?? Decimal.zero
                      : Decimal.zero;

                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  DuesPeriodLifecycle.residentMonthTitle(
                                    d.period,
                                    d.periodStatus,
                                  ),
                                  style: TextStyle(
                                    color: AppColors.textPrimary(context),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isPaid
                                      ? 'Ödendi • Borç Bulunmuyor'
                                      : 'Vadesi: ${formatDisplayDate(d.dueDate)}',
                                  style: TextStyle(
                                    color: AppColors.textSecondary(context),
                                    fontSize: 12,
                                  ),
                                ),
                                if (paidFee > Decimal.zero)
                                  Text(
                                    '${formatTry(paidFee)} gecikme dahil',
                                    style: TextStyle(
                                      color: AppColors.textSecondary(context),
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                            Flexible(
                              child: Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    formatTry(d.principalAmount + paidFee),
                                    style: TextStyle(
                                      color: AppColors.textPrimary(context),
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isPaid
                                          ? AppColors.accentGreen.withValues(
                                              alpha: 0.15,
                                            )
                                          : AppColors.accentRed.withValues(
                                              alpha: 0.15,
                                            ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      isPaid ? 'Ödendi' : 'Bekliyor',
                                      style: TextStyle(
                                        color: isPaid
                                            ? AppColors.successText(context)
                                            : AppColors.dangerText(context),
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (idx < duesList.length - 1)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: 14,
                          endIndent: 14,
                          color: AppColors.border(context),
                        ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  } else {
    final open = openDues(duesList);
    final months = open.isEmpty ? [dues] : open;
    // The oldest late month keeps the plain automation ids.
    final firstLate = months.firstWhere(
      (d) => d.delayPenalty > Decimal.zero,
      orElse: () => months.first,
    );
    final monthsTotal = months.fold<Decimal>(
      Decimal.zero,
      (total, d) => total + d.totalAmount,
    );
    AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => AppFullscreenPage(
        title: 'Aidat Borç Detayı',
        subtitle:
            '${DuesPeriodLifecycle.residentMonthTitle(dues.period, dues.periodStatus)} • KMK 20 gecikme',
        icon: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.accentCyan.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.calculate_outlined,
            color: AppColors.accentCyan,
            size: 20,
          ),
        ),
        bottomBar: AppFullscreenPage.buildBottomBar(
          context: ctx,
          children: [
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                side: BorderSide(color: AppColors.border(ctx)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                AppStrings.close,
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            testId(
              'btn_dues_detail_pay',
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  showPaymentDialog(context, controller, dues);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Öde',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final month in months) ...[
              _duesBreakdownCard(
                context,
                month,
                idSuffix: month == firstLate ? '' : '_${month.id}',
              ),
              const SizedBox(height: 12),
            ],
            if (months.length > 1)
              testId(
                'dues_detail_total',
                Text(
                  '${months.length} dönemin toplamı: ${formatTry(monthsTotal)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// How one month's amount is made up, with the KMK 20 delay fee when it is late.
Widget _duesBreakdownCard(
  BuildContext context,
  DuesLiability dues, {
  required String idSuffix,
}) {
  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.border(context)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Kat Mülkiyeti Kanunu (KMK) Madde 20 Uyarınca:',
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '• Dönem: ${DuesPeriodLifecycle.residentMonthTitle(dues.period, dues.periodStatus)}',
          style: TextStyle(color: AppColors.textPrimary(context), fontSize: 13),
        ),
        const SizedBox(height: 8),
        Text(
          '• Ana Para Aidat: ${formatTry(dues.principalAmount)}',
          style: TextStyle(
            color: AppColors.textPrimary(context),
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '• Son Ödeme Tarihi: ${dues.dueDate.day.toString().padLeft(2, '0')}.${dues.dueDate.month.toString().padLeft(2, '0')}.${dues.dueDate.year}',
          style: TextStyle(color: AppColors.textPrimary(context), fontSize: 13),
        ),
        if (dues.delayPenalty > Decimal.zero) ...[
          const SizedBox(height: 8),
          testId(
            'penalty_days$idSuffix',
            Text(
              '• Gecikme Durumu: ${dues.daysOverdue} Gün Gecikme',
              style: TextStyle(
                color: AppColors.dangerText(context),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '• Aylık Yasal Gecikme Oranı: %5 (KMK Madde 20/c)',
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.accentRed.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.accentRed.withValues(alpha: 0.2),
              ),
            ),
            child: testId(
              'penalty_formula$idSuffix',
              Text(
                '• Gecikme Tazminatı: (${formatTry(dues.principalAmount)} × %5 / 30) * ${dues.daysOverdue} = ${formatTry(dues.delayPenalty)}',
                style: TextStyle(
                  color: AppColors.dangerText(context),
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Divider(color: AppColors.border(context)),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: const Text(
                'Ödenecek Toplam Tutar:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ),
            Flexible(
              child: Text(
                formatTry(dues.totalAmount),
                style: TextStyle(
                  color: AppColors.dangerText(context),
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
