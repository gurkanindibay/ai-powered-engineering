import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';

import '../../../../testing/test_id.dart';
import '../../../../l10n/app_strings.dart';
import '../../../components/sp_dialog_pages.dart';

Widget buildCapitalProjectMetricTile(
  BuildContext context,
  String label,
  String value,
  IconData icon,
  Color color, {
  bool isHighlight = false,
  String? metricId,
}) {
  return testId(
    'capital_metric_${metricId ?? "unnamed"}',
    Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: isHighlight
            ? AppColors.accentCyan.withValues(alpha: 0.12)
            : (AppColors.isDark(context)
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.grey.shade100),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: isHighlight
            ? Border.all(color: AppColors.accentCyan.withValues(alpha: 0.3))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 14,
                color: isHighlight
                    ? AppColors.accentCyan
                    : AppColors.textSecondary(context),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                    fontWeight: FontWeight.w600,
                    color: isHighlight
                        ? AppColors.primaryText(context)
                        : AppColors.textSecondary(context),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: isHighlight ? AppColors.primaryText(context) : color,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    ),
  );
}

IconData capitalProjectCategoryIcon(String cat) {
  switch (cat) {
    case 'ELEVATOR':
      return Icons.elevator;
    case 'ROOF_FACADE':
      return Icons.roofing;
    case 'BOILER_HEATING':
      return Icons.local_fire_department;
    case 'SECURITY_SYSTEM':
      return Icons.videocam;
    case 'LANDSCAPING':
      return Icons.park;
    case 'GENERATOR':
      return Icons.bolt;
    default:
      return Icons.build;
  }
}

String formatCapitalInstallmentAccrualToast(
  Map<String, dynamic> res, {
  required int installmentNumber,
  required Decimal budget,
}) {
  final raw = res['message']?.toString().trim() ?? '';
  final formatted = formatTry(budget);
  if (raw.isEmpty) {
    return '$formatted tutarındaki $installmentNumber. taksit başarıyla tahakkuk ettirildi.';
  }
  final amountToken = RegExp(r'^₺?[\d.,]+(?=\s+tutarındaki)');
  if (raw.contains('tutarındaki') && amountToken.hasMatch(raw)) {
    return raw.replaceFirst(amountToken, formatted);
  }
  return raw;
}

Future<void> confirmCapitalInstallmentAccrual(
  BuildContext context, {
  required bool Function() isMounted,
  required Future<Map<String, dynamic>> Function(String, int)
  accrueCapitalInstallment,
  required String projectId,
  required int installmentNumber,
  required Decimal budget,
}) async {
  ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
  final confirmed = await showSpPage<bool>(
    context: context,
    builder: (ctx) => SpAlertPage(
      backgroundColor: AppColors.card(ctx),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.accentCyan.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(AppRadius.chip),
            ),
            child: const Icon(
              Icons.gavel_rounded,
              color: AppColors.accentCyan,
              size: 22,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Taksit Tahakkuk Onayı',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: Theme.of(context).textTheme.bodyLarge!.fontSize,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${formatTry(budget)} tutarındaki $installmentNumber. taksit tüm bağımsız bölümlere borç olarak tahakkuk ettirilecektir.',
            style: TextStyle(color: AppColors.textPrimary(ctx), fontSize: 13),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.accentOrange.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.accentOrange.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  SpIcons.info,
                  color: AppColors.accentOrange,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'KMK Madde 20/b uyarınca demirbaş borçları kat maliklerine yansıtılır. Mevcut avanslar, eski açık borçlar dahil olmak üzere otomatik mahsup edilebilir. Mahsup edilen tutar sonuçta gösterilir.',
                    style: TextStyle(
                      color: AppColors.warningText(context),
                      fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(
            AppStrings.cancel,
            style: TextStyle(color: AppColors.textSecondary(ctx)),
          ),
        ),
        testId(
          'btn_confirm_accrual_dialog',
          ElevatedButton(
            key: const Key('btn_confirm_accrual_dialog'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryFill,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.chip),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Tahakkuk Ettir'),
          ),
        ),
      ],
    ),
  );

  if (confirmed == true && isMounted()) {
    final res = await accrueCapitalInstallment(projectId, installmentNumber);
    if (isMounted() && context.mounted) {
      final isSuccess = res['success'] != false;
      final message = formatCapitalInstallmentAccrualToast(
        res,
        installmentNumber: installmentNumber,
        budget: budget,
      );
      final offsets = (res['advance_offsets'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      if (isSuccess && offsets.isNotEmpty) {
        await showSpPage<void>(
          context: context,
          builder: (ctx) => SpAlertPage(
            title: const Text('Tahakkuk sonucu'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message),
                const SizedBox(height: 12),
                const Text('Otomatik mahsup edilen avanslar'),
                for (final offset in offsets)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      "${offset['unit_label']} · ${offset['debtor_type'] == 'TENANT' ? 'Kiracı' : 'Kat Maliki'} · ${formatTry(readDecimal(offset, 'amount'))}",
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Tamam'),
              ),
            ],
          ),
        );
      } else if (isSuccess) {
        SpToast.success(context, message);
      } else {
        SpToast.error(
          context,
          res['message']?.toString() ?? 'Taksit tahakkuk ettirilemedi.',
        );
      }
    }
  }
}

class CapitalProjectsSubTabButton extends StatelessWidget {
  const CapitalProjectsSubTabButton({
    super.key,
    required this.index,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final int index;
  final String label;
  final bool selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return testId(
      'subtab_button_$index',
      selectableSemantics(
        selected: selected,
        child: InkWell(
          key: Key('subtab_button_$index'),
          onTap: () => onSelected(index),
          borderRadius: BorderRadius.circular(AppRadius.chip),
          child: Container(
            padding: const EdgeInsets.symmetric(
              vertical: AppSpacing.sm,
              horizontal: AppSpacing.sm,
            ),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? AppColors.accentCyan : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.chip),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                color: selected
                    ? Colors.white
                    : AppColors.textSecondary(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget buildCapitalProjectsEmptyState(
  BuildContext context, {
  required VoidCallback onStartProject,
}) {
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.xxl),
      child: Column(
        children: [
          const Icon(Icons.apartment_outlined, size: 48, color: Colors.grey),
          const SizedBox(height: 12),
          Text(
            'Henüz tanımlanmış bir demirbaş projesi bulunmuyor.',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: Theme.of(context).textTheme.bodyMedium!.fontSize,
            ),
          ),
          const SizedBox(height: 16),
          testId(
            'btn_open_first_capital_project',
            ElevatedButton.icon(
              key: const Key('btn_open_first_capital_project'),
              onPressed: onStartProject,
              icon: const Icon(Icons.add),
              label: const Text('İlk Demirbaş Projesini Başlat'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryFill,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
