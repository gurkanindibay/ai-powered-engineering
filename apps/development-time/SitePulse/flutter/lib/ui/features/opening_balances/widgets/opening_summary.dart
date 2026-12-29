import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';

import '../../../../testing/test_id.dart';
import 'opening_labels.dart';

/// The totals and flat lines, for the review step and the read-only view.
class OpeningSummary extends StatelessWidget {
  const OpeningSummary({super.key, required this.data, this.reviewing = false});

  final OpeningBalances data;
  final bool reviewing;

  @override
  Widget build(BuildContext context) {
    final draft = data.draft;
    if (draft == null) {
      return testId(
        'opening_empty',
        const SpGuidanceCard(
          key: Key('opening_empty'),
          icon: Icons.account_balance_wallet_outlined,
          title: 'Açılış bakiyesi girilmedi',
          message: 'Yönetici açılış bakiyelerini girip onayladığında burada görünür.',
        ),
      );
    }
    final labels = {
      for (final unit in data.units) unit.unitId: openingUnitLabel(unit),
    };
    Widget metric(String id, String label, Decimal amount) => testId(
      id,
      SpMetricValue(key: Key(id), label: label, value: formatTry(amount)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!reviewing) ...[
          testId(
            'opening_status',
            SpStatusBadge(
              key: const Key('opening_status'),
              label: data.confirmed ? 'Onaylandı' : 'Taslak (onaylanmadı)',
              tone: data.confirmed ? SpTone.success : SpTone.warning,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        Text(
          'Açılış tarihi ${dayTitle(draft.openingDate)}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(firstYearText(draft.openingDate, data.fiscalYearStartMonth)),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.xl,
          runSpacing: AppSpacing.md,
          children: [
            metric('opening_total_cash', 'Kasa', draft.cash),
            metric('opening_total_bank', 'Banka', draft.bank),
            metric('opening_total_reserve', 'Yedek akçe', draft.reserve),
            metric(
              'opening_total_vendors',
              'Tedarikçi borcu',
              draft.vendorPayables,
            ),
            metric('opening_total_debts', 'Daire borçları', draft.totalDebts),
            metric(
              'opening_total_credits',
              'Daire alacakları (avans)',
              draft.totalCredits,
            ),
          ],
        ),
        if (draft.lines.isNotEmpty) const Divider(height: AppSpacing.xl),
        for (final line in draft.lines)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(labels[line.unitId] ?? 'Daire ${line.unitId}'),
            subtitle: Text(
              [
                openingLineTitle(line),
                if (line.lateFee > Decimal.zero)
                  'gecikme ${formatTry(line.lateFee)}',
                if (line.note != null) line.note!,
              ].join(' · '),
            ),
            trailing: Text(formatTry(line.total)),
          ),
        if (data.corrections.isNotEmpty) ...[
          const Divider(height: AppSpacing.xl),
          Text(
            'Düzeltme geçmişi',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final (index, item) in data.corrections.indexed)
            testId(
              'opening_correction_$index',
              ListTile(
                key: Key('opening_correction_$index'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  [
                    item.target.label,
                    if (item.unitId != null)
                      labels[item.unitId] ?? 'Daire ${item.unitId}',
                  ].join(' · '),
                ),
                subtitle: Text(
                  '${screenDate(item.effectiveDate)} · '
                  '${formatTry(item.oldTotal)} → ${formatTry(item.newTotal)} · '
                  '${item.reason}'
                  '${item.createdBy == null ? '' : ' · ${item.createdBy}'}',
                ),
              ),
            ),
        ],
      ],
    );
  }
}
