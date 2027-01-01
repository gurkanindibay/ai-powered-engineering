import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../testing/test_id.dart';
import '../design_system/sp_filter_chip.dart';
import 'app_fullscreen_page.dart';
import 'audit_labels.dart';

/// Conditions a SaaS admin should look at on a tenant.
List<String> siteWarnings(TenantSiteItem site) => [
  if (site.totalUnits == 0) 'Dairesi yok',
  if (site.adminName.isEmpty) 'Yönetici yok',
  if (site.overdueAmount > Decimal.zero) 'Gecikmiş borç',
  // The manager cannot sign in, so the platform has to renew the password.
  if (site.adminCredential?.temporaryPasswordExpired ?? false)
    'Yönetici şifresi süresi doldu',
];

/// Collected share of what was billed, or a dash when nothing was billed.
String collectionRateLabel(Decimal collected, Decimal billed) =>
    billed > Decimal.zero
    ? '%${(collected * Decimal.fromInt(100) / billed).toDecimal(scaleOnInfinitePrecision: 4).toStringAsFixed(1).replaceAll('.', ',')}'
    : '—';

Widget siteWarningBadges(TenantSiteItem site) => Wrap(
  spacing: 6,
  runSpacing: 6,
  children: [
    for (final warning in siteWarnings(site))
      SpStatusBadge(label: warning, tone: SpTone.warning),
  ],
);

String _statusLabel(String status) => switch (status) {
  'ACTIVE' => 'Aktif',
  'TRIAL' => 'Deneme',
  'SUSPENDED' => 'Askıda',
  _ => recordStatusLabel(status),
};

String _fold(String text) =>
    text.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();

enum SiteSort {
  registry('Varsayılan sıra'),
  name('Ada göre'),
  overdue('Gecikmiş alacağa göre'),
  units('Daire sayısına göre');

  final String label;
  const SiteSort(this.label);
}

/// Searchable, filterable and sortable list of the registered sites.
class SaasSiteDirectory extends StatefulWidget {
  final List<TenantSiteItem> sites;
  final Widget Function(BuildContext context, TenantSiteItem site) itemBuilder;

  const SaasSiteDirectory({
    super.key,
    required this.sites,
    required this.itemBuilder,
  });

  @override
  State<SaasSiteDirectory> createState() => _SaasSiteDirectoryState();
}

class _SaasSiteDirectoryState extends State<SaasSiteDirectory> {
  String _query = '';
  String _status = '';
  String _plan = '';
  bool _attentionOnly = false;
  bool _filtersExpanded = false;
  SiteSort _sort = SiteSort.registry;

  List<TenantSiteItem> get _visible {
    final query = _fold(_query.trim());
    final result = widget.sites
        .where(
          (s) =>
              (query.isEmpty ||
                  _fold('${s.name} ${s.city} ${s.adminName} ${s.adminEmail}')
                      .contains(query)) &&
              (_status.isEmpty || s.status == _status) &&
              (_plan.isEmpty || s.planType == _plan) &&
              (!_attentionOnly || siteWarnings(s).isNotEmpty),
        )
        .toList();
    switch (_sort) {
      case SiteSort.registry:
        break;
      case SiteSort.name:
        result.sort((a, b) => _fold(a.name).compareTo(_fold(b.name)));
      case SiteSort.overdue:
        result.sort((a, b) => b.overdueAmount.compareTo(a.overdueAmount));
      case SiteSort.units:
        result.sort((a, b) => b.totalUnits.compareTo(a.totalUnits));
    }
    return result;
  }

  Widget _dropdown<T>(
    String id,
    T value,
    Map<T, String> options,
    ValueChanged<T> onChanged,
  ) =>
      // Grows with its longest option so no label is cut off.
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 220),
        child: IntrinsicWidth(
          child: testId(
            id,
            DropdownButtonFormField<T>(
              key: Key(id),
              initialValue: value,
              isExpanded: true,
              items: [
                for (final option in options.entries)
                  DropdownMenuItem(
                    value: option.key,
                    child: Text(option.value),
                  ),
              ],
              onChanged: (next) {
                if (next != null) setState(() => onChanged(next));
              },
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final statuses = {for (final s in widget.sites) s.status};
    final plans = {for (final s in widget.sites) s.planType};
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.phone;
    final filters = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _dropdown('saas_site_status_filter', _status, {
          '': 'Tüm durumlar',
          for (final s in statuses) s: _statusLabel(s),
        }, (v) => _status = v),
        _dropdown('saas_site_plan_filter', _plan, {
          '': 'Tüm paketler',
          for (final p in plans) p: TenantPlanType.labelFor(p),
        }, (v) => _plan = v),
        _dropdown('saas_site_sort', _sort, {
          for (final sort in SiteSort.values) sort: sort.label,
        }, (v) => _sort = v),
        SpFilterChip(
          id: 'saas_site_attention_filter',
          label: 'Dikkat gerektirenler',
          tone: SpTone.warning,
          selected: _attentionOnly,
          onSelected: () => setState(() => _attentionOnly = !_attentionOnly),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        testId(
          'saas_site_search',
          TextFormField(
            textInputAction: TextInputAction.search,
            key: const Key('saas_site_search'),
            onChanged: (value) => setState(() => _query = value),
            decoration: const InputDecoration(
              labelText: 'Site, şehir veya yönetici ara',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (!compact)
          filters
        else ...[
          OutlinedButton.icon(
            onPressed: () =>
                setState(() => _filtersExpanded = !_filtersExpanded),
            icon: const Icon(Icons.filter_list),
            label: Text(_filtersExpanded ? 'Filtreleri gizle' : 'Filtreler'),
          ),
          if (_filtersExpanded) ...[
            const SizedBox(height: AppSpacing.sm),
            filters,
          ],
        ],
        const SizedBox(height: AppSpacing.md),
        if (visible.isEmpty)
          const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Text('Filtreye uyan site yok.', textAlign: TextAlign.center),
          )
        else
          for (final site in visible) widget.itemBuilder(context, site),
      ],
    );
  }
}

/// Health view of one tenant, with the actions a platform admin can take on it.
void showSiteDetail(
  BuildContext context,
  TenantSiteItem site, {
  void Function(TenantSiteItem site)? onEdit,
  void Function(TenantSiteItem site)? onResetPassword,
}) {
  final rows = <(String, String)>[
    ('Durum', _statusLabel(site.status)),
    ('Paket', TenantPlanType.labelFor(site.planType)),
    ('Şehir', site.city.isEmpty ? '—' : site.city),
    ('Adres', site.address.isEmpty ? '—' : site.address),
    ('Bloklar', site.blocks.join(', ')),
    ('Daire sayısı', '${site.totalUnits}'),
    ('Yönetici', site.adminName.isEmpty ? '—' : site.adminName),
    (
      'İletişim',
      [site.adminPhone, site.adminEmail].where((v) => v.isNotEmpty).join(' • '),
    ),
    ('Tahakkuk', formatTry(site.monthlyCollectionVolume)),
    ('Tahsilat', formatTry(site.collectedAmount)),
    (
      'Tahsilat Oranı',
      collectionRateLabel(site.collectedAmount, site.monthlyCollectionVolume),
    ),
  ];
  AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) {
      // The page holds a snapshot of the site, so it closes before an action.
      void act(void Function(TenantSiteItem site) action) {
        Navigator.pop(ctx);
        action(site);
      }

      return AppFullscreenPage(
        title: site.name,
        subtitle: 'Site sağlık özeti',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            siteWarningBadges(site),
            const SizedBox(height: AppSpacing.sm),
            SpMetricValue(
              label: 'Gecikmiş',
              value: formatTry(site.overdueAmount),
              tone: site.overdueAmount > Decimal.zero
                  ? SpTone.danger
                  : SpTone.neutral,
              large: true,
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (onResetPassword != null && site.adminName.isNotEmpty)
                  testId(
                    'btn_detail_reset_password',
                    FilledButton.icon(
                      key: const Key('btn_detail_reset_password'),
                      onPressed: () => act(onResetPassword),
                      icon: const Icon(SpIcons.accessKey, size: 18),
                      label: const Text('Şifre Yenile'),
                    ),
                  ),
                if (onEdit != null)
                  testId(
                    'btn_detail_edit_site',
                    OutlinedButton.icon(
                      key: const Key('btn_detail_edit_site'),
                      onPressed: () => act(onEdit),
                      icon: const Icon(SpIcons.edit, size: 18),
                      label: const Text('Düzenle'),
                    ),
                  ),
              ],
            ),
            for (final (label, value) in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(label),
                subtitle: Text(value),
              ),
          ],
        ),
      );
    },
  );
}
