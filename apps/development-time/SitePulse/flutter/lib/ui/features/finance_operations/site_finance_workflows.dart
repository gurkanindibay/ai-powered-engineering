import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/platform_env.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';

import 'finance_workflow.dart';

FinanceField unitField(List<FinanceRecord> units, [String initial = '']) =>
    FinanceField(
      'unit_id',
      'Bağımsız bölüm',
      initial: initial,
      options: {for (final unit in units) unit.text('id'): unit.text('label')},
    );

Future<void> showLeases(
  BuildContext context,
  FinanceOperationsRepository repo,
) => showFinanceWorkflow(
  context,
  title: 'Kira sözleşmeleri ve KMK 22',
  load: () async =>
      (await repo.units(), await repo.leases(), await repo.jointExposure()),
  build: (context, data, reload) {
    final (units, leases, exposure) = data;
    final labels = unitField(units).options;
    void edit([FinanceRecord? lease]) => openFinanceForm(
      context,
      reload,
      title: lease == null
          ? 'Kira sözleşmesi ekle'
          : 'Kira sözleşmesini güncelle',
      fields: [
        if (lease == null) unitField(units),
        FinanceField(
          'tenant_name',
          'Kiracı adı',
          initial: lease?.text('tenant_name') ?? '',
        ),
        FinanceField(
          'tenant_user_ref',
          'Kiracı kullanıcı referansı',
          optional: true,
          initial: lease?.text('tenant_user_ref') ?? '',
        ),
        FinanceField(
          'monthly_rent',
          'Aylık kira',
          kind: FinanceFieldKind.money,
          initial: lease?.text('monthly_rent').replaceAll('.', ',') ?? '',
        ),
        FinanceField(
          'lease_start',
          'Başlangıç (YYYY-AA-GG)',
          kind: FinanceFieldKind.date,
          initial: lease?.text('lease_start') ?? '',
        ),
        FinanceField(
          'lease_end',
          'Bitiş (YYYY-AA-GG)',
          kind: FinanceFieldKind.date,
          optional: true,
          initial: lease?.text('lease_end') ?? '',
        ),
        FinanceField(
          'rent_paid_through',
          'Kiranın ödendiği son gün (YYYY-AA-GG)',
          kind: FinanceFieldKind.date,
          optional: true,
          initial: lease?.text('rent_paid_through') ?? '',
        ),
      ],
      save: (body) => repo.saveLease({
        ...body,
        if (lease != null) 'unit_id': lease.text('unit_id'),
      }),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        financeActions([
          if (units.isNotEmpty)
            financeAction(
              'finance_ops_new_lease',
              'Kira sözleşmesi ekle',
              () => edit(),
            ),
          financeAction(
            'finance_ops_rent_certificate',
            'Kira mahsup belgesi',
            () => showFinanceForm(
              context,
              title: 'Kira mahsup belgesi',
              fields: const [FinanceField('receipt', 'Makbuz numarası')],
              save: (body) async {
                final receipt = body.text('receipt');
                final bytes = await repo.rentCertificate(receipt);
                final downloaded = downloadBytes(
                  'kira-mahsup-$receipt.pdf',
                  bytes,
                  'application/pdf',
                );
                if (context.mounted && !downloaded) {
                  SpToast.warning(
                    context,
                    'PDF indirme bu platformda desteklenmiyor.',
                  );
                }
              },
            ),
          ),
        ]),
        financeRows([
          for (final lease in leases)
            ListTile(
              title: Text(lease.text('tenant_name')),
              subtitle: Text(
                '${labels[lease.text('unit_id')] ?? lease.text('unit_id')} · ${lease.money('monthly_rent')}',
              ),
              trailing: lease['active'] == true
                  ? financeAction(
                      'finance_ops_lease_${lease.id}',
                      'Düzenle',
                      () => edit(lease),
                    )
                  : const Text('Sona erdi'),
            ),
        ], 'Kira sözleşmesi yok'),
        Text(
          'Kiracılardan talep edilebilen toplam · ${exposure.money('total_claimable')}',
        ),
        Text(exposure.text('legal_note')),
        for (final row in exposure.rows('rows'))
          ListTile(
            title: Text(row.text('unit_label')),
            subtitle: Text(
              '${row.text('tenant_name')} · Kira sınırı ${row.money('rent_cap')} · Malik borcu ${row.money('owner_open_operational')}',
            ),
            trailing: Text(row.money('claimable_from_tenant')),
          ),
      ],
    );
  },
);

/// How the typed total splits into the consumption and fixed parts.
String? heatSplitPreview(Map<String, String> texts) {
  final total = MoneyFormatter.tryParse(texts['total_cost'] ?? '');
  final typed = (texts['consumption_share_percent'] ?? '').replaceAll(',', '.');
  final percent = typed.isEmpty
      ? Decimal.fromInt(70)
      : RegExp(r'^\d+(?:\.\d+)?$').hasMatch(typed)
      ? Decimal.parse(typed)
      : null;
  if (total == null ||
      total <= Decimal.zero ||
      percent == null ||
      percent > Decimal.fromInt(100)) {
    return null;
  }
  final consumption = (total * percent * Decimal.parse('0.01')).round(scale: 2);
  return 'Toplam ${formatTry(total)} = Tüketim ${formatTry(consumption)} + '
      'Sabit ${formatTry(total - consumption)}';
}

Future<void> showHeatPeriods(
  BuildContext context,
  FinanceOperationsRepository repo,
) => showFinanceWorkflow(
  context,
  title: 'Isınma gideri paylaşımı',
  load: repo.heatPeriods,
  build: (context, periods, reload) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      financeActions([
        financeAction(
          'finance_ops_new_heat',
          'Isınma dönemi ekle',
          () => openFinanceForm(
            context,
            reload,
            title: 'Isınma dönemi ekle',
            fields: const [
              FinanceField('label', 'Dönem adı'),
              FinanceField(
                'period_start',
                'Başlangıç (YYYY-AA-GG)',
                kind: FinanceFieldKind.date,
              ),
              FinanceField(
                'period_end',
                'Bitiş (YYYY-AA-GG)',
                kind: FinanceFieldKind.date,
              ),
              FinanceField(
                'total_cost',
                'Toplam gider',
                kind: FinanceFieldKind.money,
              ),
              FinanceField(
                'consumption_share_percent',
                'Tüketim payı (%)',
                kind: FinanceFieldKind.percent,
                optional: true,
                helper:
                    'Boş bırakılırsa %70 uygulanır. Tüketim payı sayaç '
                    'okumalarına, kalanı arsa payı ağırlığına göre dağıtılır.',
              ),
              FinanceField(
                'due_date',
                'Son ödeme günü (YYYY-AA-GG)',
                kind: FinanceFieldKind.date,
              ),
            ],
            preview: heatSplitPreview,
            save: repo.createHeatPeriod,
          ),
        ),
      ]),
      financeRows([
        for (final period in periods)
          ListTile(
            title: Text(period.text('label')),
            subtitle: Text(
              '${period.text('period_start')} · ${period.text('period_end')}',
            ),
            trailing: financeAction(
              'finance_ops_heat_${period.id}',
              'Aç',
              () async {
                await _showHeatPeriod(context, repo, period);
                if (context.mounted) reload();
              },
            ),
          ),
      ], 'Isınma dönemi yok'),
    ],
  ),
);

Future<void> _showHeatPeriod(
  BuildContext outer,
  FinanceOperationsRepository repo,
  FinanceRecord period,
) => showFinanceWorkflow(
  outer,
  title: period.text('label'),
  load: () async => (await repo.heatPeriod(period.id), await repo.units()),
  build: (context, data, reload) {
    final (detail, units) = data;
    final draft = detail.text('status') == 'DRAFT';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Toplam gider · ${detail.money('total_cost')}'),
        Text(draft ? 'Taslak' : 'Onaylandı'),
        Text(detail.text('legal_note')),
        financeActions([
          if (draft && units.isNotEmpty)
            financeAction(
              'finance_ops_heat_reading',
              'Sayaç okuması gir',
              () => openFinanceForm(
                context,
                reload,
                title: 'Sayaç okuması gir',
                fields: [
                  unitField(units),
                  const FinanceField(
                    'previous_reading',
                    'Önceki endeks',
                    kind: FinanceFieldKind.decimal,
                  ),
                  const FinanceField(
                    'current_reading',
                    'Güncel endeks',
                    kind: FinanceFieldKind.decimal,
                  ),
                  const FinanceField(
                    'area_weight',
                    'Alan ağırlığı',
                    kind: FinanceFieldKind.integer,
                    optional: true,
                  ),
                ],
                save: (body) => repo.recordHeatReadings(period.id, {
                  'readings': [body],
                }),
              ),
            ),
          if (draft && detail.rows('shares').isNotEmpty)
            financeAction(
              'finance_ops_heat_approve',
              'Isınma giderini onayla',
              () => openFinanceForm(
                context,
                reload,
                title: 'Isınma giderini tahakkuk ettir',
                fields: const [],
                save: (_) => repo.approveHeatPeriod(period.id),
              ),
            ),
        ]),
        financeRows([
          for (final share in detail.rows('shares'))
            ListTile(
              title: Text(share.text('unit_label')),
              subtitle: Text(
                'Sabit ${share.money('fixed_amount')} · Tüketim ${share.money('consumption_amount')}',
              ),
              trailing: Text(share.money('total_amount')),
            ),
        ], 'Hesaplanan pay yok'),
      ],
    );
  },
);
