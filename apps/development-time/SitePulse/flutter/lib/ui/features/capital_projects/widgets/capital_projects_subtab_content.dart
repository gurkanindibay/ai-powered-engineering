import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';

import '../../../../testing/test_id.dart';
import '../../../components/tr_formats.dart';

class CapitalProjectsSubTabContent extends StatelessWidget {
  const CapitalProjectsSubTabContent({
    super.key,
    required this.activeSubTab,
    required this.project,
    required this.installments,
    required this.shares,
    required this.disbursements,
    required this.onAccrueInstallment,
    required this.onRecordDisbursement,
    this.onCollectShare,
  });

  final int activeSubTab;
  final CapitalProjectItem project;
  final List<CapitalProjectInstallmentItem> installments;
  final List<UnitCapitalShareItem> shares;
  final List<CapitalContractorDisbursementItem> disbursements;
  final Future<void> Function(
    String projectId,
    int installmentNumber,
    Decimal budget,
  )
  onAccrueInstallment;
  final void Function(String projectId) onRecordDisbursement;
  final void Function(UnitCapitalShareItem share)? onCollectShare;

  /// The share shown beside an amount follows that amount, so equal
  /// installments never carry the rounding remainder of a stored percentage.
  Decimal _shareOfBudget(CapitalProjectInstallmentItem installment) {
    if (project.totalBudget <= Decimal.zero) return installment.percentage;
    return (installment.installmentBudget *
            Decimal.fromInt(100) /
            project.totalBudget)
        .toDecimal(scaleOnInfinitePrecision: 4)
        .round(scale: 2);
  }

  @override
  Widget build(BuildContext context) {
    final proj = project;

    if (activeSubTab == 0) {
      // 0: Taksit Planı & Tahakkuk
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Taksitlendirme Planı (${installments.length} Taksit)',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: Theme.of(context).textTheme.bodyMedium!.fontSize,
                    color: AppColors.textPrimary(context),
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  'Toplam: ${formatTry(proj.totalBudget)}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryText(context),
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: installments.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, idx) {
              final inst = installments[idx];
              return Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: AppColors.isDark(context)
                      ? Colors.white.withValues(alpha: 0.03)
                      : Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border(context)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: inst.isAccrued
                            ? AppColors.accentGreen.withValues(alpha: 0.15)
                            : AppColors.accentOrange.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(AppRadius.chip),
                      ),
                      child: Icon(
                        inst.isAccrued
                            ? Icons.check_circle_outline
                            : Icons.schedule,
                        color: inst.isAccrued
                            ? AppColors.accentGreen
                            : AppColors.accentOrange,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${inst.installmentNumber}. Taksit (${trShare(_shareOfBudget(inst))})',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: Theme.of(context)
                                  .textTheme
                                  .bodyMedium!
                                  .fontSize,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Son Ödeme: ${trDay(inst.dueDate.toIso8601String())}',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize:
                                  Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.fontSize ??
                                  12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatTry(inst.installmentBudget),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: Theme.of(context)
                                .textTheme
                                .bodyMedium!
                                .fontSize,
                            color: AppColors.textPrimary(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (inst.isAccrued)
                          testId(
                            'installment_accrued_${inst.installmentNumber}',
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.accentGreen.withValues(
                                  alpha: 0.15,
                                ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Tahakkuk Etti',
                                style: TextStyle(
                                  color: AppColors.successText(context),
                                  fontSize:
                                      Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.fontSize ??
                                      12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          )
                        else if (proj.projectStatus !=
                            CapitalProjectStatus.cancelled)
                          testId(
                            'btn_accrue_installment_${inst.installmentNumber}',
                            ElevatedButton(
                              key: Key(
                                'btn_accrue_installment_${inst.installmentNumber}',
                              ),
                              onPressed: () => onAccrueInstallment(
                                proj.id,
                                inst.installmentNumber,
                                inst.installmentBudget,
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryFill,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: AppSpacing.xs,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                elevation: 0,
                              ),
                              child: Text(
                                'Tahakkuk Ettir',
                                style: TextStyle(
                                  fontSize:
                                      Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.fontSize ??
                                      12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      );
    } else if (activeSubTab == 1) {
      // 1: Kat Malikleri Payları
      final totalLandShare = shares.fold(0, (sum, s) => sum + s.landShare);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Kat Malikleri Demirbaş Dağılım Tablosu',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: Theme.of(context).textTheme.bodyMedium!.fontSize,
                    color: AppColors.textPrimary(context),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accentCyan.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Yalnızca Ev Sahipleri Borçlandırılır (KMK 20)',
                  style: TextStyle(
                    fontSize:
                        Theme.of(context).textTheme.bodySmall?.fontSize ?? 12,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryText(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: shares.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (context, idx) {
              final share = shares[idx];
              return Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: AppColors.isDark(context)
                      ? Colors.white.withValues(alpha: 0.02)
                      : Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border(context)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.accentCyan.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(AppRadius.chip),
                      ),
                      child: Text(
                        unitLabel(share.block, share.unitNumber),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryText(context),
                          fontSize:
                              Theme.of(context).textTheme.bodySmall?.fontSize ??
                              12,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            share.ownerName,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppColors.textPrimary(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Builder(
                            builder: (context) {
                              final prevShare = share.previousOwnerShare;
                              final hasPrevShare =
                                  prevShare != null && prevShare > Decimal.zero;
                              final currentShare = hasPrevShare
                                  ? ((share.totalProjectShare - prevShare) >
                                            Decimal.zero
                                        ? share.totalProjectShare - prevShare
                                        : Decimal.zero)
                                  : share.totalProjectShare;
                              final prevLabel = (share.previousOwnerName ?? '')
                                  .trim();
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  testId(
                                    'unit_share_${share.block}_${share.unitNumber}',
                                    Text(
                                      hasPrevShare
                                          ? 'Arsa Payı: ${share.landShare}/$totalLandShare • Mevcut malik: ${formatTry(currentShare)}'
                                          : 'Arsa Payı: ${share.landShare}/$totalLandShare • Toplam Pay: ${formatTry(share.totalProjectShare)}',
                                      style: TextStyle(
                                        color: AppColors.textSecondary(context),
                                        fontSize:
                                            Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.fontSize ??
                                            12,
                                      ),
                                    ),
                                  ),
                                  if (hasPrevShare)
                                    Text(
                                      prevLabel.isEmpty
                                          ? 'Önceki Malikler: ${formatTry(prevShare)}'
                                          : 'Eski malik ($prevLabel): ${formatTry(prevShare)}',
                                      style: TextStyle(
                                        color: AppColors.textSecondary(context),
                                        fontSize:
                                            Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.fontSize ??
                                            12,
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'Ödenen: ${formatTry(share.totalPaid)}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize:
                                Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.fontSize ??
                                12,
                            color: AppColors.successText(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          share.isSettled
                              ? 'Tamamı Ödendi'
                              : 'Kalan: ${formatTry(share.remainingDebt)}',
                          style: TextStyle(
                            fontSize:
                                Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.fontSize ??
                                12,
                            fontWeight: FontWeight.bold,
                            color: share.isSettled
                                ? AppColors.successText(context)
                                : AppColors.warningText(context),
                          ),
                        ),
                        if (share.currentOwnerAccruedDebt > Decimal.zero &&
                            share.currentOwnerDueIds.isNotEmpty &&
                            onCollectShare != null) ...[
                          const SizedBox(height: 4),
                          testId(
                            'btn_collect_unit_share_${share.unitId}',
                            TextButton.icon(
                              key: Key(
                                'btn_collect_unit_share_${share.unitId}',
                              ),
                              onPressed: () => onCollectShare!(share),
                              icon: const Icon(
                                Icons.payments_outlined,
                                size: 14,
                              ),
                              label: const Text('Tahsil Et'),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      );
    } else {
      // 2: Müteahhit Hakedişleri
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Müteahhit / Tedarikçi Hakediş Ödemeleri',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: Theme.of(context).textTheme.bodyMedium!.fontSize,
                    color: AppColors.textPrimary(context),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              testId(
                'btn_record_disbursement',
                ElevatedButton.icon(
                  key: const Key('btn_record_disbursement'),
                  onPressed: () => onRecordDisbursement(proj.id),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.warningFill,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.chip),
                    ),
                    elevation: 0,
                  ),
                  icon: const Icon(Icons.add, size: 14),
                  label: Text(
                    'Hakediş Kaydet',
                    style: TextStyle(
                      fontSize:
                          Theme.of(context).textTheme.bodySmall?.fontSize ?? 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (disbursements.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Text(
                  'Bu proje için henüz kaydedilmiş bir hakediş ödemesi yok.',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 13,
                  ),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: disbursements.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                final d = disbursements[idx];
                return Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.isDark(context)
                        ? Colors.white.withValues(alpha: 0.02)
                        : Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        decoration: BoxDecoration(
                          color: AppColors.accentOrange.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(AppRadius.chip),
                        ),
                        child: const Icon(
                          Icons.receipt_long,
                          color: AppColors.accentOrange,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              d.milestoneName,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: AppColors.textPrimary(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Alıcı: ${d.recipientName} • Fatura: ${d.invoiceNumber ?? 'Belirtilmedi'}',
                              style: TextStyle(
                                color: AppColors.textSecondary(context),
                                fontSize:
                                    Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.fontSize ??
                                    12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            formatTry(d.amount),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: Theme.of(context)
                                  .textTheme
                                  .bodyMedium!
                                  .fontSize,
                              color: AppColors.warningText(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            trDay(d.disbursementDate.toIso8601String()),
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize:
                                  Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.fontSize ??
                                  12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      );
    }
  }
}
