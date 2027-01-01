import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/l10n/presubmit_strings.dart';
import 'package:sitepulse/testing/test_id.dart';
import 'package:sitepulse/platform_env.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tonal_button.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';

import '../../components/tr_formats.dart';
import '../../components/collapsible_note.dart';

import 'finance_workflow.dart';
import 'heat_readings_page.dart';

String _unitName(FinanceRecord unit) => unit.text('block_name').isEmpty
    ? unit.text('label')
    : unitLabel(unit.text('block_name'), unit.text('unit_number'));

FinanceField unitField(List<FinanceRecord> units, [String initial = '']) =>
    FinanceField(
      'unit_id',
      'Bağımsız bölüm',
      initial: initial,
      options: {for (final unit in units) unit.text('id'): _unitName(unit)},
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

const heatAllocationKeys = <String, String>{
  'AREA_M2': 'm²',
  'LAND_SHARE': 'Arsa payı',
  'EQUAL': 'Eşit',
};

/// Shown instead of a split the server would refuse (`missing_area_message`).
String heatMissingAreaWarning(String labels) =>
    'm² paylaşımı için alan bilgisi eksik daireler: $labels. '
    'Daire m² bilgilerini girin veya başka bir anahtar seçin.';

/// The split preview of one heating form; the flat areas are read once per form.
Widget? Function(FinanceRecord) heatBreakdown(
  FinanceOperationsRepository repo,
) {
  Future<List<FinanceRecord>>? areas;
  return (values) => _heatPreview(
    repo,
    values,
    () => areas ??= repo.unitFloorAreas().onError((error, stack) {
      areas = null; // Read again on the next try.
      Error.throwWithStackTrace(error!, stack);
    }),
  );
}

/// The server's per-unit split of the typed values, once they are complete.
Widget? _heatPreview(
  FinanceOperationsRepository repo,
  FinanceRecord values,
  Future<List<FinanceRecord>> Function() unitAreas,
) {
  final total = values['total_cost'] as String?;
  final percent = values['consumption_share_percent'] as String?;
  final key = values['allocation_key'] as String?;
  if (total == null || percent == null || key == null) return null;
  final amount = readDecimalOrNull(values, 'total_cost');
  if (amount == null || amount <= Decimal.zero) return null;
  final body = {
    'total_cost': total,
    'consumption_share_percent': percent,
    'allocation_key': key,
  };
  return _HeatUnitPreview(
    key: ValueKey('heat_preview_$total|$percent|$key'), // testid-lint: ignore
    load: () async {
      // The m² split is refused while a flat has no area, so ask first.
      if (key == 'AREA_M2') {
        final missing = [
          for (final unit in await unitAreas())
            if (unit['floor_area_m2'] == null) unit.text('unit_label'),
        ];
        if (missing.isNotEmpty) return {'missing_areas': missing.join(', ')};
      }
      return repo.previewHeatPeriod(body);
    },
  );
}

class _HeatUnitPreview extends StatefulWidget {
  const _HeatUnitPreview({super.key, required this.load});

  final Future<FinanceRecord> Function() load;

  @override
  State<_HeatUnitPreview> createState() => _HeatUnitPreviewState();
}

class _HeatUnitPreviewState extends State<_HeatUnitPreview> {
  Timer? _debounce;
  Future<FinanceRecord>? _split;

  @override
  void initState() {
    super.initState();
    // Waits for a pause in typing before asking the server.
    _debounce = Timer(const Duration(milliseconds: 300), () {
      final split = widget.load();
      setState(() {
        _split = split;
      });
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<FinanceRecord>(
    future: _split,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Text(AppStrings.userErrorMessage(snapshot.error!));
      }
      final split = snapshot.data;
      if (split == null) return const SizedBox.shrink();
      if (split['missing_areas'] case final String labels) {
        return testId(
          'finance_ops_preview_missing_areas',
          Text(
            heatMissingAreaWarning(labels),
            key: const ValueKey('finance_ops_preview_missing_areas'),
          ),
        );
      }
      return Column(
        children: [
          const Text(
            'Tahmini daire payları (sayaç okumaları girilince tüketim payı '
            'yeniden hesaplanır)',
          ),
          for (final share in split.rows('shares'))
            testId(
              'finance_ops_preview_${share.text('unit_id')}',
              ListTile(
                key: ValueKey('finance_ops_preview_${share.text('unit_id')}'),
                dense: true,
                title: Text(share.text('unit_label')),
                trailing: Text(share.money('total_amount')),
              ),
            ),
          testId(
            'finance_ops_preview_total',
            Text(
              'Daire payları toplamı ${split.money('total_amount')}',
              key: const ValueKey('finance_ops_preview_total'),
            ),
          ),
        ],
      );
    },
  );
}

Future<void> _showUnitAreas(
  BuildContext outer,
  FinanceOperationsRepository repo,
) => showFinanceWorkflow(
  outer,
  title: 'Daire m² bilgileri',
  load: repo.unitFloorAreas,
  build: (context, units, reload) => financeRows([
    for (final unit in units)
      ListTile(
        title: Text(unit.text('unit_label')),
        subtitle: Text(
          unit['floor_area_m2'] == null
              ? 'm² girilmedi'
              : '${unit.text('floor_area_m2').replaceAll('.', ',')} m²',
        ),
        trailing: financeAction(
          'finance_ops_area_${unit.text('unit_id')}',
          'm² gir',
          () => openFinanceForm(
            context,
            reload,
            title: '${unit.text('unit_label')} alanı',
            fields: [
              FinanceField(
                'floor_area_m2',
                'Daire alanı (m²)',
                kind: FinanceFieldKind.decimal,
                initial: unit.text('floor_area_m2'),
              ),
            ],
            save: (body) => repo.setUnitFloorArea({
              'unit_id': unit.text('unit_id'),
              ...body,
            }),
          ),
        ),
      ),
  ], 'Daire yok'),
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
  FinanceOperationsRepository repo, {
  bool readOnly = false,
  FutureOr<void> Function({String? unitId})? onOpenResidents,
}) => showFinanceWorkflow(
  context,
  title: 'Isınma gideri paylaşımı',
  load: repo.heatPeriods,
  build: (listContext, periods, reload) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!readOnly)
        financeActions([
          financeAction(
            'finance_ops_new_heat',
            'Isınma dönemi ekle',
            () => openFinanceForm(
              listContext,
              reload,
              title: 'Isınma dönemi ekle',
              fields: const [
                FinanceField('label', 'Dönem adı'),
                FinanceField(
                  'period_start',
                  'Başlangıç',
                  kind: FinanceFieldKind.date,
                ),
                FinanceField(
                  'period_end',
                  'Bitiş',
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
                  initial: '70',
                  helper:
                      'Tüketim payı sayaç okumalarına, kalanı seçilen paylaşım '
                      'anahtarına göre dağıtılır.',
                ),
                FinanceField(
                  'allocation_key',
                  'Paylaşım anahtarı (kalan pay)',
                  initial: 'AREA_M2',
                  options: heatAllocationKeys,
                ),
                FinanceField(
                  'due_date',
                  'Son ödeme günü',
                  kind: FinanceFieldKind.date,
                  atLeast: 'period_end',
                  atLeastMessage:
                      'Son ödeme günü dönem bitişinden önce olamaz.',
                ),
              ],
              preview: heatSplitPreview,
              breakdown: heatBreakdown(repo),
              save: repo.createHeatPeriod,
            ),
          ),
          financeAction(
            'finance_ops_heat_areas',
            'Daire m² bilgileri',
            () async {
              await _showUnitAreas(listContext, repo);
              if (listContext.mounted) reload();
            },
          ),
        ]),
      financeRows([
        for (final period in periods)
          ListTile(
            title: Text(period.text('label')),
            subtitle: Text(
              '${trDay(period.text('period_start'))} – ${trDay(period.text('period_end'))} · '
              '${period.text('status') == 'DRAFT' ? 'Taslak' : 'Onaylandı'}',
            ),
            trailing: financeAction(
              'finance_ops_heat_${period.id}',
              'Aç',
              () async {
                final earlier =
                    periods
                        .where(
                          (item) =>
                              item
                                  .text('period_start')
                                  .compareTo(period.text('period_start')) <
                              0,
                        )
                        .toList()
                      ..sort(
                        (a, b) => a
                            .text('period_start')
                            .compareTo(b.text('period_start')),
                      );
                final previousByUnit = <String, String>{};
                if (earlier.isNotEmpty) {
                  try {
                    final previous = await repo.heatPeriod(earlier.last.id);
                    for (final reading in previous.rows('readings')) {
                      final current = reading['current_reading'];
                      final unitId = reading.text('unit_id');
                      if (current != null && unitId.isNotEmpty) {
                        previousByUnit[unitId] = current.toString();
                      }
                    }
                  } catch (_) {
                    // Without the last period the reading can still be typed.
                  }
                }
                if (!listContext.mounted) return;
                await _showHeatPeriod(
                  listContext,
                  repo,
                  period,
                  readOnly,
                  previousByUnit: previousByUnit,
                  onOpenResidents: onOpenResidents,
                );
                if (listContext.mounted) reload();
              },
            ),
          ),
      ], 'Isınma dönemi yok'),
    ],
  ),
);

/// What approval will charge, shown before it is confirmed.
Widget _heatCharges(FinanceRecord detail) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    Text('Son ödeme günü · ${trDay(detail.text('due_date'))}'),
    for (final share in detail.rows('shares'))
      ListTile(
        title: Text(share.text('unit_label')),
        trailing: Text(share.money('total_amount')),
      ),
    Text('Toplam · ${detail.money('total_cost')}'),
  ],
);

Future<void> _showHeatPeriod(
  BuildContext outer,
  FinanceOperationsRepository repo,
  FinanceRecord period,
  bool readOnly, {
  Map<String, String> previousByUnit = const {},
  FutureOr<void> Function({String? unitId})? onOpenResidents,
}) => showFinanceWorkflow(
  outer,
  title: period.text('label'),
  load: () async => (
    await repo.heatPeriod(period.id),
    readOnly ? <FinanceRecord>[] : await repo.units(),
  ),
  build: (context, data, reload) {
    final (detail, units) = data;
    final draft = detail.text('status') == 'DRAFT';
    final equalSplit = detail.text('allocation_key') == 'EQUAL';
    final shares = detail.rows('shares');
    final unread = [
      for (final share in shares)
        if (share['reading_missing'] == true) share.text('unit_label'),
    ];
    final ownerlessUnitIds =
        (detail['ownerless_unit_ids'] as List?)
            ?.map((e) => e.toString())
            .where((id) => id.isNotEmpty)
            .toList() ??
        const <String>[];
    final warning = detail['warning'] == null
        ? ''
        : detail.text('warning').trim();
    final approvalBlocked =
        unread.isNotEmpty || ownerlessUnitIds.isNotEmpty || warning.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Toplam gider · ${detail.money('total_cost')}'),
        Text(draft ? 'Taslak' : 'Onaylandı'),
        CollapsibleNote(
          summary: 'Tüketim payı sayaç okumalarına, kalan pay seçilen paylaşım anahtarına göre dağıtılır.',
          details: detail.text('legal_note'),
          expandLabel: 'Mevzuat',
        ),
        if (warning.isNotEmpty) ...[
          const SizedBox(height: 8),
          testId(
            'finance_ops_heat_warning',
            SpGuidanceCard(
              key: const Key('finance_ops_heat_warning'),
              icon: Icons.warning_amber_rounded,
              tone: SpTone.warning,
              title: ownerlessUnitIds.isNotEmpty
                  ? PresubmitStrings.heatOwnerMissingTitle
                  : PresubmitStrings.heatPreviewIssueTitle,
              message: warning,
              action:
                  draft &&
                      ownerlessUnitIds.isNotEmpty &&
                      onOpenResidents != null
                  ? SpTonalButton(
                      id: 'finance_ops_heat_open_residents',
                      label: PresubmitStrings.heatGoToUnitForOwnerLabel(
                        ownerlessUnitIds.length,
                      ),
                      icon: SpIcons.personAdd,
                      tone: SpTone.warning,
                      onPressed: () async {
                        await onOpenResidents(unitId: ownerlessUnitIds.first);
                        if (context.mounted) reload();
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 8),
        ],
        financeActions([
          if (draft && units.isNotEmpty)
            financeAction(
              'finance_ops_heat_readings_table',
              PresubmitStrings.heatReadingsTable,
              () async {
                final saved = await AppFullscreenPage.push<bool>(
                  context: context,
                  builder: (_) => HeatReadingsPage(
                    units: unitField(units).options,
                    existingReadings: {
                      for (final reading in detail.rows('readings'))
                        reading.text('unit_id'): reading,
                    },
                    previousReadings: previousByUnit,
                    showAreaWeight: !equalSplit,
                    save: (readings) => repo.recordHeatReadings(period.id, {
                      'readings': readings,
                    }),
                  ),
                );
                if (saved == true && context.mounted) reload();
              },
            ),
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
                  FinanceField(
                    'previous_reading',
                    'Önceki endeks',
                    kind: FinanceFieldKind.decimal,
                    valueFrom: (values) => previousByUnit[values['unit_id']],
                  ),
                  const FinanceField(
                    'current_reading',
                    'Güncel endeks',
                    kind: FinanceFieldKind.decimal,
                    atLeast: 'previous_reading',
                    atLeastMessage:
                        'Güncel endeks önceki endeksten küçük olamaz.',
                  ),
                  if (!equalSplit)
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
          if (!readOnly && draft && shares.isNotEmpty)
            financeAction(
              'finance_ops_heat_approve',
              'Isınma giderini onayla',
              approvalBlocked
                  ? null
                  : () => openFinanceForm(
                      context,
                      reload,
                      title: 'Isınma gideri onayı',
                      fields: const [],
                      breakdown: (_) => _heatCharges(detail),
                      submitLabel:
                          'Tahakkuk ettir (${detail.money('total_cost')})',
                      save: (_) async {
                        await repo.approveHeatPeriod(period.id);
                        if (!context.mounted) return;
                        SpToast.success(
                          context,
                          '${detail.money('total_cost')} ısınma gideri '
                          '${shares.length} daireye tahakkuk ettirildi.',
                        );
                      },
                    ),
            ),
        ]),
        if (draft && unread.isNotEmpty)
          Text('Onay için okuması eksik daireler: ${unread.join(', ')}'),
        financeRows(
          [
            for (final share in shares)
              ListTile(
                title: Text(share.text('unit_label')),
                subtitle: Text(
                  share['reading_missing'] == true
                      ? 'Okuma bekliyor · Sabit ${share.money('fixed_amount')}'
                      : unread.isNotEmpty
                      ? 'Sabit ${share.money('fixed_amount')} · Tüketim tüm okumalar girilince hesaplanır'
                      : 'Sabit ${share.money('fixed_amount')} · Tüketim ${share.money('consumption_amount')}',
                ),
                trailing: unread.isEmpty
                    ? Text(share.money('total_amount'))
                    : null,
              ),
          ],
          'Hesaplanan pay yok',
          emptyHint: units.isEmpty
              ? 'Daire sayaç okumaları girilince paylar hesaplanır.'
              : '${units.length} dairenin okuması gerekli.',
        ),
      ],
    );
  },
);
