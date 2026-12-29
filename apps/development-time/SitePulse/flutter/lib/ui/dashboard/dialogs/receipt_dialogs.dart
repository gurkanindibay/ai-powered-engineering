import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/past_unit_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';

import '../../../domain/logging/app_logger.dart';
import '../../../l10n/app_strings.dart';
import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import '../../payments/resident_statement_page.dart';
import '../../payments/statement_receipts.dart';
import 'resident_receipt_detail_page.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';

import '../dashboard_controller.dart';

void showReceiptsDialog(
  BuildContext context,
  DashboardController controller, {
  PastUnitRepository? pastUnitRepository,
  PaymentsPhase2Repository? statementRepository,
}) {
  // An advance offset is a paid row too, but collects no money and has no receipt.
  final creditTransactions = controller.accountTransactions
      .where((t) => t.isCredit && t.receiptNumber != null)
      .toList();

  AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => AppFullscreenPage(
      title: 'Ödeme Makbuzları & Dekontlar',
      subtitle: controller.activeUnit.id.isEmpty
          ? controller.userSession.siteName
          : '${controller.activeUnit.siteName} • ${unitLabel(controller.activeUnit.block, controller.activeUnit.unitNo)}',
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
      child: creditTransactions.isNotEmpty
          ? Column(
              children: creditTransactions.map((tx) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildReceiptItem(context, controller, tx),
                );
              }).toList(),
            )
          : _PastUnitsReceiptsFallback(
              pastUnitRepository: pastUnitRepository,
              statementRepository: statementRepository,
            ),
    ),
  );
}

class _PastUnitReceiptsGroup {
  const _PastUnitReceiptsGroup({
    required this.unit,
    required this.receipts,
  });

  final PastUnit unit;
  final List<StatementReceipt> receipts;
}

class _PastUnitsReceiptsFallback extends StatefulWidget {
  const _PastUnitsReceiptsFallback({
    this.pastUnitRepository,
    this.statementRepository,
  });

  final PastUnitRepository? pastUnitRepository;
  final PaymentsPhase2Repository? statementRepository;

  @override
  State<_PastUnitsReceiptsFallback> createState() =>
      _PastUnitsReceiptsFallbackState();
}

class _PastUnitsReceiptsFallbackState
    extends State<_PastUnitsReceiptsFallback> {
  bool _loading = false;
  List<_PastUnitReceiptsGroup> _groups = const [];

  @override
  void initState() {
    super.initState();
    final pastRepo =
        widget.pastUnitRepository ?? RepositoryRegistry.pastUnitsOrNull();
    if (pastRepo != null) {
      _loading = true;
      _load(pastRepo);
    }
  }

  Future<void> _load(PastUnitRepository pastRepo) async {
    final statementRepo =
        widget.statementRepository ?? RepositoryRegistry.paymentsPhase2OrNull();
    try {
      final units = await pastRepo.pastUnits();
      final groups = <_PastUnitReceiptsGroup>[];
      for (final unit in units) {
        var receipts = const <StatementReceipt>[];
        if (statementRepo != null) {
          try {
            final statement = await statementRepo.statement(unit.unitId);
            receipts = statement.receipts;
          } catch (e, stack) {
            AppLogger.warn(
              'Past unit statement unavailable',
              tag: 'Receipts',
              error: e,
              stackTrace: stack,
            );
          }
        }
        groups.add(_PastUnitReceiptsGroup(unit: unit, receipts: receipts));
      }
      if (mounted) {
        setState(() {
          _groups = groups;
          _loading = false;
        });
      }
    } catch (e, stack) {
      AppLogger.warn(
        'Past units unavailable',
        tag: 'Receipts',
        error: e,
        stackTrace: stack,
      );
      if (mounted) {
        setState(() {
          _groups = const [];
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_groups.isEmpty) {
      return Center(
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
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: Text(
            'Geçmiş dairelerim',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final group in _groups)
          Card(
            margin: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                testId(
                  'receipts_past_unit_${group.unit.unitId}',
                  ListTile(
                    key: Key('receipts_past_unit_${group.unit.unitId}'),
                    leading: const Icon(Icons.history),
                    title: Text(group.unit.unitLabel),
                    subtitle: const Text('Makbuzlar ve iadeler'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => AppFullscreenPage.push<Object?>(
                      context: context,
                      builder: (_) => ResidentStatementPage(
                        unitId: group.unit.unitId,
                        subtitle: group.unit.unitLabel,
                        historyOnly: true,
                        repository: widget.statementRepository,
                      ),
                    ),
                  ),
                ),
                if (group.receipts.isNotEmpty) ...[
                  const Divider(height: 1),
                  for (final receipt in group.receipts)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                      ),
                      child: StatementReceiptRow(receipt: receipt),
                    ),
                ],
              ],
            ),
          ),
      ],
    );
  }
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
    builder: (ctx) => ResidentReceiptDetailPage(
      loadReceipt: () => controller.fetchReceipt(
        tx.receiptNumber ?? tx.id,
        siteId: controller.activeUnit.siteId,
      ),
      transactionTitle: tx.title,
      transactionAmount: tx.amount,
      transactionDate: tx.date,
      transactionSubtitle: tx.subtitle,
      siteAndUnitLabel: controller.activeUnit.id.isEmpty
          ? (controller.activeUnit.siteName.isNotEmpty
                ? controller.activeUnit.siteName
                : controller.siteName)
          : '${controller.activeUnit.siteName.isNotEmpty ? controller.activeUnit.siteName : controller.siteName} • ${unitLabel(controller.activeUnit.block, controller.activeUnit.unitNo)}',
    ),
  );
}
