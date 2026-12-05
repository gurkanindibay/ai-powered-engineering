import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';
import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../dashboard_controller.dart';

void showReceiptsDialog(BuildContext context, DashboardController controller) {
  final creditTransactions = controller.accountTransactions
      .where((t) => t.isCredit)
      .toList();

  AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => AppFullscreenPage(
      title: 'Ödeme Makbuzları & Dekontlar',
      subtitle:
          '${controller.activeUnit.siteName} • ${controller.activeUnit.block} Blok D:${controller.activeUnit.unitNo}',
      icon: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.accentCyan.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(
          Icons.receipt_long,
          color: AppColors.accentCyan,
          size: 20,
        ),
      ),
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: ctx,
        children: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryFill,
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
      child: creditTransactions.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(
                  children: [
                    Icon(
                      Icons.receipt_outlined,
                      size: 48,
                      color: AppColors.textSecondary(context),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Henüz onaylanmış bir ödeme dekontu bulunmuyor.',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: creditTransactions.map((tx) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildReceiptItem(context, controller, tx),
                );
              }).toList(),
            ),
    ),
  );
}

Widget _buildReceiptItem(
  BuildContext context,
  DashboardController controller,
  AccountTransactionItem tx,
) {
  return buttonSemantics(
    child: InkWell(
      onTap: () => showSingleReceiptDetailDialog(context, controller, tx),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.accentGreen.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.receipt_outlined,
                size: 18,
                color: AppColors.accentGreen,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tx.title,
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${tx.date} • ${tx.subtitle}',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 12,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  tx.amountStr,
                  style: TextStyle(
                    color: AppColors.successText(context),
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Görüntüle',
                      style: TextStyle(
                        color: AppColors.primaryText(context),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      Icons.chevron_right,
                      size: 12,
                      color: AppColors.accentCyan,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

void showSingleReceiptDetailDialog(
  BuildContext context,
  DashboardController controller,
  AccountTransactionItem tx,
) {
  AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => AppFullscreenPage(
      title: 'Ödeme Dekontu Detayı',
      subtitle: 'Resmi Dijital Tahsilat Belgesi',
      icon: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.accentGreen.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(
          Icons.verified,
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
              backgroundColor: AppColors.primaryFill,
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
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.card(context),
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
                    'TAHSİLAT MAKBUZU',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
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
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'ONAYLANDI',
                    style: TextStyle(
                      color: AppColors.successText(context),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Center(
              child: Column(
                children: [
                  testId(
                    'home_receipt_amount',
                    Text(
                      tx.amountStr,
                      style: TextStyle(
                        color: AppColors.successText(context),
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tx.title,
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Divider(color: AppColors.border(context)),
            const SizedBox(height: 12),
            testId(
              'home_receipt_number',
              _buildReceiptRow(
                context,
                'İşlem / Makbuz No:',
                tx.receiptNumber ?? tx.id,
              ),
            ),
            const SizedBox(height: 8),
            _buildReceiptRow(context, 'İşlem Tarihi:', tx.date),
            const SizedBox(height: 8),
            _buildReceiptRow(
              context,
              'Site & Daire:',
              '${controller.activeUnit.siteName.isNotEmpty ? controller.activeUnit.siteName : controller.siteName} • ${controller.activeUnit.block} Blok D:${controller.activeUnit.unitNo}',
            ),
            const SizedBox(height: 8),
            _buildReceiptRow(
              context,
              'Ödeyen:',
              controller.activeUnit.ownerName.isNotEmpty
                  ? controller.activeUnit.ownerName
                  : (controller.isTestMode ? 'Ahmet Yılmaz' : 'Daire Sakini'),
            ),
            const SizedBox(height: 8),
            _buildReceiptRow(context, 'Açıklama:', tx.subtitle),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.background(context),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.security,
                    size: 16,
                    color: AppColors.accentGreen,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Bu makbuz SitePulse elektronik aidat yönetim sistemi tarafından doğrulanmıştır.',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _buildReceiptRow(BuildContext context, String label, String value) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Flexible(
        child: Text(
          label,
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 12,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: TextStyle(
            color: AppColors.textPrimary(context),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}
