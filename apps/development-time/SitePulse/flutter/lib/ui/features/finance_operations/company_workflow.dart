import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse/ui/navigation/sub_view.dart';
import 'package:decimal/decimal.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';

import '../../../testing/test_id.dart';
import '../../components/tr_formats.dart';
import 'finance_workflow.dart';

Future<void> showCompanies(
  BuildContext context,
  FinanceOperationsRepository repo,
  List<TenantSiteItem> sites, {
  ValueNotifier<String?>? view,
}) => showFinanceWorkflow(
  context,
  title: 'Yönetim şirketleri',
  load: repo.companies,
  build: (context, companies, reload) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      financeAction(
        'finance_ops_create_company',
        'Şirket ekle',
        () => openFinanceForm(
          context,
          reload,
          title: 'Yönetim şirketi ekle',
          submitLabel: 'Kaydet',
          fieldErrors: _companyFieldErrors,
          fields: const [
            FinanceField('name', 'Şirket adı *'),
            FinanceField(
              'tax_id',
              'Vergi numarası *',
              kind: FinanceFieldKind.taxId,
            ),
            FinanceField('tax_office', 'Vergi dairesi *'),
            FinanceField('address', 'Adres', optional: true),
          ],
          save: repo.createCompany,
        ),
      ),
      financeRows(
        [
          for (final company in companies)
            ListTile(
              title: Text(company.text('name')),
              subtitle: Text(
                'Şirket no ${company.id} · ${company.text('tax_office')}',
              ),
              trailing: _withView(
                view,
                SubViewPage(
                  path: 'companies/${company.id}',
                  fallback: 'companies',
                  open: () async {
                    await _showCompany(context, repo, company, sites);
                    reload();
                  },
                  builder: (context, open) => financeAction(
                    'finance_ops_company_${company.id}',
                    'Aç',
                    open,
                  ),
                ),
              ),
            ),
        ],
        'Yönetim şirketi yok',
        emptyHint: '"Şirket ekle" ile ilk yönetim şirketini kaydedin.',
      ),
    ],
  ),
);

/// Pushed pages are outside the dashboard's [SubViewScope]; hand it on.
Widget _withView(ValueNotifier<String?>? view, Widget child) =>
    view == null ? child : SubViewScope(view: view, child: child);

Future<void> _deleteCompany(
  BuildContext context,
  FinanceOperationsRepository repo,
  FinanceRecord company,
) async {
  final confirmed = await showSpConfirmDialog(
    context,
    title: 'Şirket silinsin mi?',
    message:
        '${company.text('name')} silinecek. Site bağlantıları ve üyelikler de kaldırılır. Geri alınamaz.',
    confirmLabel: 'Şirketi sil',
    destructive: true,
    confirmKey: 'btn_confirm_delete_company',
  );
  if (!confirmed || !context.mounted) return;
  try {
    await repo.deleteCompany(company.id);
    if (context.mounted) Navigator.pop(context);
  } catch (error) {
    if (!context.mounted) return;
    // An invoice may have been issued since the page was loaded.
    if (error is ApiException && error.code == 'COMPANY_HAS_INVOICES') {
      SpToast.error(context, _invoicedCompanyMessage);
    } else {
      SpToast.exception(context, error);
    }
  }
}

const _invoicedCompanyMessage =
    'Hizmet faturası kesilmiş bir şirket silinemez.';

Map<String, String> _companyFieldErrors(Object error) =>
    error is ApiException && error.code == 'COMPANY_TAX_ID_EXISTS'
    ? const {'tax_id': 'Bu vergi numarasıyla kayıtlı bir şirket var.'}
    : const {};

Future<void> _showSite(
  BuildContext context,
  FinanceOperationsRepository repo,
  int companyId,
  FinanceRecord site,
  VoidCallback reload,
) async {
  final siteId = site.text('site_id');
  await AppFullscreenPage.push<void>(
    context: context,
    builder: (page) => AppFullscreenPage(
      title: site.text('site_name'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Aylık hizmet bedeli · ${site.money('monthly_fee')}'),
          Text('KDV oranı · %${site.text('vat_rate')}'),
          const SizedBox(height: AppSpacing.md),
          financeActions([
            financeAction(
              'finance_ops_edit_fee',
              'Ücreti güncelle',
              () => openFinanceForm(
                page,
                () => Navigator.pop(page),
                title: 'Hizmet bedelini güncelle',
                submitLabel: 'Kaydet',
                fields: [
                  FinanceField(
                    'monthly_fee',
                    'Aylık hizmet bedeli',
                    kind: FinanceFieldKind.money,
                    initial: site.text('monthly_fee').replaceAll('.', ','),
                  ),
                  FinanceField(
                    'vat_rate',
                    'KDV oranı (%)',
                    kind: FinanceFieldKind.percent,
                    initial: site.text('vat_rate'),
                  ),
                ],
                save: (body) async {
                  await repo.updateCompanySite(companyId, siteId, body);
                  if (page.mounted) {
                    SpToast.success(page, 'Hizmet bedeli güncellendi.');
                  }
                },
              ),
            ),
            financeAction('finance_ops_detach_site', 'Bağlantıyı kaldır', () async {
              final confirmed = await showSpConfirmDialog(
                page,
                title: 'Site bağlantısı kaldırılsın mı?',
                message:
                    '${site.text('site_name')} bu şirketin portföyünden çıkar.',
                confirmLabel: 'Bağlantıyı kaldır',
                destructive: true,
                confirmKey: 'btn_confirm_detach_site',
              );
              if (!confirmed || !page.mounted) return;
              try {
                await repo.detachCompanySite(companyId, siteId);
                if (page.mounted) Navigator.pop(page);
              } catch (error) {
                if (page.mounted) SpToast.exception(page, error);
              }
            }),
          ]),
        ],
      ),
    ),
  );
  reload();
}

Future<void> _showCompany(
  BuildContext context,
  FinanceOperationsRepository repo,
  FinanceRecord company,
  List<TenantSiteItem> sites,
) => showFinanceWorkflow(
  context,
  title: company.text('name'),
  load: () async => (
    await repo.companySummary(company.id),
    await repo.feeInvoices(company.id),
    await repo.companyOptions(),
    await repo.companyMembers(company.id),
  ),
  build: (context, data, reload) {
    final (summary, invoices, options, members) = data;
    final siteNames = {for (final site in sites) site.id: site.name};
    final bound = {
      for (final id in options['bound_site_ids'] as List) id.toString(),
    };
    final free = [
      for (final s in sites)
        if (!bound.contains(s.id)) s,
    ];
    final memberIds = {for (final m in members) m.text('user_ref')};
    final users = [
      for (final u in options.rows('users'))
        if (!memberIds.contains(u.text('id'))) u,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        financeActions([
          if (free.isNotEmpty)
            financeAction(
              'finance_ops_attach_site',
              'Site bağla',
              () => openFinanceForm(
                context,
                reload,
                title: 'Şirkete site bağla',
                submitLabel: 'Bağla',
                fields: [
                  FinanceField(
                    'site_id',
                    'Site',
                    options: {for (final s in free) s.id: s.name},
                    subtitles: {
                      for (final s in free)
                        s.id: '${s.city} · ${s.totalUnits} bağımsız bölüm',
                    },
                    searchable: true,
                  ),
                  const FinanceField(
                    'monthly_fee',
                    'Aylık hizmet bedeli',
                    kind: FinanceFieldKind.money,
                  ),
                  const FinanceField(
                    'vat_rate',
                    'KDV oranı (%)',
                    kind: FinanceFieldKind.percent,
                    optional: true,
                  ),
                ],
                save: (body) async {
                  await repo.attachSite(company.id, body);
                  if (context.mounted) {
                    SpToast.success(context, 'Site şirkete bağlandı.');
                  }
                },
              ),
            ),
          financeAction('finance_ops_add_member', 'Üye ekle', () async {
            final added = await showFinanceForm(
              context,
              title: 'Şirkete üye ekle',
              submitLabel: 'Ekle',
              fields: [
                FinanceField(
                  'user_ref',
                  'Site yöneticisi',
                  options: {
                    for (final u in users)
                      u['id'].toString(): u.text('full_name'),
                  },
                  subtitles: {
                    for (final u in users) u['id'].toString(): u.text('email'),
                  },
                  searchable: true,
                ),
              ],
              save: (body) => repo.addCompanyMember(company.id, body),
            );
            if (!added || !context.mounted) return;
            reload();
            SpToast.success(context, 'Üye eklendi.');
          }),
          financeAction(
            'finance_ops_issue_fees',
            'Hizmet faturası düzenle',
            () => _issueFees(context, reload, repo, company.id, siteNames),
          ),
          financeAction('finance_ops_edit_company', 'Şirketi düzenle', () {
            final current = summary.record('company');
            openFinanceForm(
              context,
              reload,
              title: 'Yönetim şirketini düzenle',
              submitLabel: 'Kaydet',
              fieldErrors: _companyFieldErrors,
              fields: [
                FinanceField(
                  'name',
                  'Şirket adı *',
                  initial: current.text('name'),
                ),
                FinanceField(
                  'tax_id',
                  'Vergi numarası *',
                  kind: FinanceFieldKind.taxId,
                  initial: current.text('tax_id'),
                ),
                FinanceField(
                  'tax_office',
                  'Vergi dairesi *',
                  initial: current.text('tax_office'),
                ),
                FinanceField(
                  'address',
                  'Adres',
                  optional: true,
                  initial: current.text('address'),
                ),
              ],
              save: (body) => repo.updateCompany(company.id, body),
            );
          }),
        ]),
        const SizedBox(height: AppSpacing.md),
        _PortfolioSummary(
          summary,
          onSiteTap: (site) =>
              _showSite(context, repo, company.id, site, reload),
        ),
        Text('Üyeler', style: Theme.of(context).textTheme.titleMedium),
        financeRows(
          [
            for (final member in members)
              ListTile(
                key: ValueKey('finance_ops_member_${member['membership_id']}'),
                contentPadding: EdgeInsets.zero,
                title: Text(_memberName(member)),
                subtitle: Text(
                  member.text('email'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: financeAction(
                  'finance_ops_remove_member_${member['membership_id']}',
                  'Çıkar',
                  () => _removeMember(context, repo, company, member, reload),
                ),
              ),
          ],
          'Şirkette üye yok',
          emptyHint:
              '"Üye ekle" ile portföyü görebilecek bir yönetici ekleyin.',
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Hizmet faturaları',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        financeRows(
          [
            for (final invoice in invoices)
              testId(
                'finance_ops_invoice_${invoice.id}',
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  key: ValueKey('finance_ops_invoice_${invoice.id}'),
                  title: Text(
                    '${siteNames[invoice.text('site_id')] ?? 'Site'} · ${trMonthLabel(invoice.text('period'))}',
                  ),
                  subtitle: Text(
                    '${_documentLabel(invoice)} · ${_invoiceStatusLabel(invoice)}',
                  ),
                  trailing: Text(invoice.money('total_amount')),
                  onTap: () => _showInvoice(
                    context,
                    invoice,
                    siteNames[invoice.text('site_id')] ?? 'Site',
                  ),
                ),
              ),
          ],
          'Hizmet faturası yok',
          emptyHint: '"Hizmet faturası düzenle" ile bir dönemi faturalayın.',
        ),
        // Deleting the company is kept apart from the everyday actions.
        const Divider(height: AppSpacing.xl),
        testId(
          'finance_ops_delete_company',
          OutlinedButton.icon(
            key: const ValueKey('finance_ops_delete_company'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.dangerText(context),
            ),
            icon: const Icon(SpIcons.delete, size: 18),
            label: const Text('Şirketi sil'),
            onPressed: invoices.isEmpty
                ? () => _deleteCompany(context, repo, company)
                : null,
          ),
        ),
        if (invoices.isNotEmpty) const Text(_invoicedCompanyMessage),
      ],
    );
  },
);

String _memberName(FinanceRecord member) => member.text('full_name').isEmpty
    ? 'Hesap bulunamadı'
    : member.text('full_name');

Future<void> _removeMember(
  BuildContext context,
  FinanceOperationsRepository repo,
  FinanceRecord company,
  FinanceRecord member,
  VoidCallback reload,
) async {
  final confirmed = await showSpConfirmDialog(
    context,
    title: 'Üye çıkarılsın mı?',
    message:
        '${_memberName(member)} artık ${company.text('name')} portföyünü göremez.',
    confirmLabel: 'Üyeyi çıkar',
    destructive: true,
    confirmKey: 'btn_confirm_remove_member',
  );
  if (!confirmed || !context.mounted) return;
  try {
    await repo.removeCompanyMember(company.id, member['membership_id'] as int);
    if (!context.mounted) return;
    reload();
    SpToast.success(context, 'Üye çıkarıldı.');
  } catch (error) {
    if (context.mounted) SpToast.exception(context, error);
  }
}

/// Picks a month, shows what would be invoiced, and issues only on consent.
Future<void> _issueFees(
  BuildContext context,
  VoidCallback reload,
  FinanceOperationsRepository repo,
  int companyId,
  Map<String, String> siteNames,
) async {
  final now = DateTime.now();
  final months = <String, String>{
    for (var back = -1; back < 12; back++)
      DateTime(
        now.year,
        now.month - back,
      ).toIso8601String().substring(0, 7): trMonthLabel(
        DateTime(now.year, now.month - back).toIso8601String().substring(0, 7),
      ),
  };
  var period = '';
  var preview = const <FinanceRecord>[];
  final chosen = await showFinanceForm(
    context,
    title: 'Hizmet faturası düzenle',
    submitLabel: 'Önizle',
    fields: [FinanceField('period', 'Fatura dönemi', options: months)],
    save: (body) async {
      period = body['period'] as String;
      preview = await repo.issueFeeInvoices(companyId, {
        'period': period,
        'preview': true,
      });
    },
  );
  if (!chosen || !context.mounted) return;
  if (preview.isEmpty) {
    SpToast.info(
      context,
      '${months[period]} için faturalanacak site yok (dönem zaten faturalanmış olabilir).',
    );
    return;
  }
  final confirmed = await showSpConfirmDialog(
    context,
    title: '${preview.length} hizmet faturası kesilsin mi?',
    message: [
      'Dönem: ${months[period]}',
      for (final invoice in preview)
        '${siteNames[invoice.text('site_id')] ?? 'Site'}: matrah '
            '${invoice.money('net_amount')} + KDV ${invoice.money('vat_amount')} '
            '= ${invoice.money('total_amount')}',
      'Genel toplam: ${formatTry(preview.fold(Decimal.zero, (sum, invoice) => sum + readDecimal(invoice, 'total_amount')))}',
    ].join('\n'),
    confirmLabel: 'Faturaları kes',
  );
  if (!confirmed || !context.mounted) return;
  try {
    final issued = await repo.issueFeeInvoices(companyId, {'period': period});
    if (context.mounted) {
      SpToast.success(context, '${issued.length} fatura kesildi.');
    }
  } catch (error) {
    if (context.mounted) {
      SpToast.error(context, AppStrings.userErrorMessage(error));
    }
  }
  reload();
}

String _documentLabel(FinanceRecord invoice) =>
    switch (invoice.text('document_type')) {
      'E_FATURA' => 'e-Fatura',
      'E_ARSIV' => 'e-Arşiv',
      _ => 'Fatura',
    };

String _invoiceStatusLabel(FinanceRecord invoice) =>
    switch (invoice.text('status')) {
      'ISSUED' => 'Kesildi',
      'CANCELLED' => 'İptal edildi',
      _ => 'Durum bilinmiyor',
    };

Future<void> _showInvoice(
  BuildContext context,
  FinanceRecord invoice,
  String siteName,
) => AppFullscreenPage.push<void>(
  context: context,
  builder: (_) => AppFullscreenPage(
    title: '$siteName · ${trMonthLabel(invoice.text('period'))}',
    subtitle: '${_documentLabel(invoice)} · ${_invoiceStatusLabel(invoice)}',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Belge numarası (ETTN): ${invoice.text('integrator_uuid')}'),
        Text('Düzenleme tarihi: ${trDayInTurkey(invoice.text('issued_at'))}'),
        Text('Matrah: ${invoice.money('net_amount')}'),
        Text('KDV: ${invoice.money('vat_amount')}'),
        Text('Toplam: ${invoice.money('total_amount')}'),
      ],
    ),
  ),
);

Future<void> showPortfolio(
  BuildContext context,
  FinanceOperationsRepository repo,
) async {
  FinanceRecord? summary;
  final loaded = await showFinanceForm(
    context,
    title: 'Şirket portföyü',
    fields: const [
      FinanceField(
        'company_id',
        'Şirket numarası',
        kind: FinanceFieldKind.integer,
      ),
    ],
    save: (body) async =>
        summary = await repo.portfolioSummary(body['company_id'] as int),
  );
  if (!loaded || !context.mounted) return;
  final selected = summary!;
  await AppFullscreenPage.push<void>(
    context: context,
    builder: (_) => AppFullscreenPage(
      title: selected.record('company').text('name'),
      child: _PortfolioSummary(selected),
    ),
  );
}

class _PortfolioSummary extends StatelessWidget {
  const _PortfolioSummary(this.summary, {this.onSiteTap});
  final FinanceRecord summary;
  final void Function(FinanceRecord site)? onSiteTap;

  @override
  Widget build(BuildContext context) {
    final company = summary.record('company');
    final sites = summary.rows('sites');
    final units = sites.fold<int>(0, (sum, s) => sum + (s['units'] as int));
    final text = Theme.of(context).textTheme;
    Widget kpi(String label, String value) => Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: SpMetricValue(label: label, value: value, large: true),
      ),
    );
    final details = [
      if (company.text('tax_id').isNotEmpty)
        'Vergi no ${company.text('tax_id')}',
      company.text('tax_office'),
      company.text('address'),
    ].where((v) => v.isNotEmpty).join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (details.isNotEmpty) Text(details),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            kpi('Toplam açık alacak', summary.money('total_receivables')),
            kpi('Aylık hizmet bedelleri', summary.money('total_monthly_fees')),
            kpi('Site sayısı', '${sites.length}'),
            kpi('Bağımsız bölüm', '$units'),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        financeRows(
          [
            for (final site in sites)
              if (MediaQuery.sizeOf(context).width < AppBreakpoints.phone)
                InkWell(
                  key: ValueKey('finance_ops_site_${site.text('site_id')}'),
                  onTap: onSiteTap == null ? null : () => onSiteTap!(site),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(site.text('site_name'), style: text.titleSmall),
                        const SizedBox(height: 4),
                        for (final line in [
                          '${site.text('units')} bağımsız bölüm',
                          '${site['overdue_units'] ?? site.text('overdue_items')} gecikmiş daire',
                          '${site.text('open_cases')} açık takip',
                          'Bu ay tahsilat ${_rate(site)}',
                          '${site['pending_expense_approvals'] ?? 0} onay bekleyen gider',
                          'Hizmet bedeli ${site.money('monthly_fee')}',
                        ])
                          Text(line, style: text.bodySmall),
                        const SizedBox(height: 4),
                        Text(
                          'Açık alacak: ${site.money('open_receivables')}',
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ListTile(
                  key: ValueKey('finance_ops_site_${site.text('site_id')}'),
                  contentPadding: EdgeInsets.zero,
                  onTap: onSiteTap == null ? null : () => onSiteTap!(site),
                  title: Text(site.text('site_name')),
                  subtitle: Text(
                    [
                      '${site.text('units')} bağımsız bölüm',
                      '${site['overdue_units'] ?? site.text('overdue_items')} gecikmiş daire',
                      '${site.text('open_cases')} açık takip',
                      'Bu ay tahsilat ${_rate(site)}',
                      '${site['pending_expense_approvals'] ?? 0} onay bekleyen gider',
                      'Hizmet bedeli ${site.money('monthly_fee')}',
                    ].join(' · '),
                  ),
                  trailing: Text(
                    'Açık alacak: ${site.money('open_receivables')}',
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
          ],
          'Portföye bağlı site yok',
          emptyHint: '"Site bağla" ile şirketin yönettiği siteleri ekleyin.',
        ),
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }

  /// The server sends the rate as a percentage, or null with nothing due.
  String _rate(FinanceRecord site) => site['collection_rate_this_month'] == null
      ? '—'
      : '%${site.text('collection_rate_this_month').replaceAll('.', ',')}';
}
