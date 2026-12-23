import 'package:flutter/material.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';

import 'finance_workflow.dart';

Future<void> showCompanies(
  BuildContext context,
  FinanceOperationsRepository repo,
  List<TenantSiteItem> sites,
) => showFinanceWorkflow(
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
          fields: const [
            FinanceField('name', 'Şirket adı'),
            FinanceField(
              'tax_id',
              'Vergi numarası',
              kind: FinanceFieldKind.taxId,
            ),
            FinanceField('tax_office', 'Vergi dairesi'),
            FinanceField('address', 'Adres', optional: true),
          ],
          save: repo.createCompany,
        ),
      ),
      financeRows([
        for (final company in companies)
          ListTile(
            title: Text(company.text('name')),
            subtitle: Text(
              'Şirket no ${company.id} · ${company.text('tax_office')}',
            ),
            trailing: financeAction(
              'finance_ops_company_${company.id}',
              'Aç',
              () => _showCompany(context, repo, company, sites),
            ),
          ),
      ], 'Yönetim şirketi yok', emptyHint: '"Şirket ekle" ile ilk yönetim şirketini kaydedin.'),
    ],
  ),
);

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
  ),
  build: (context, data, reload) {
    final (summary, invoices, options) = data;
    final siteNames = {for (final site in sites) site.id: site.name};
    final bound = {
      for (final id in options['bound_site_ids'] as List) id.toString(),
    };
    final free = [for (final s in sites) if (!bound.contains(s.id)) s];
    final users = options.rows('users');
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
                    kind: FinanceFieldKind.decimal,
                    optional: true,
                  ),
                ],
                save: (body) => repo.attachSite(company.id, body),
              ),
            ),
          financeAction(
            'finance_ops_add_member',
            'Üye ekle',
            () => openFinanceForm(
              context,
              reload,
              title: 'Şirkete üye ekle',
              fields: [
                FinanceField(
                  'user_ref',
                  'Site yöneticisi',
                  options: {
                    for (final u in users)
                      u['id'].toString(): u.text('full_name'),
                  },
                  subtitles: {
                    for (final u in users)
                      u['id'].toString(): u.text('email'),
                  },
                  searchable: true,
                ),
              ],
              save: (body) => repo.addCompanyMember(company.id, body),
            ),
          ),
          financeAction(
            'finance_ops_issue_fees',
            'Hizmet faturası düzenle',
            () => openFinanceForm(
              context,
              reload,
              title: 'Hizmet faturası düzenle',
              fields: const [
                FinanceField(
                  'period',
                  'Fatura dönemi (YYYY-AA)',
                  kind: FinanceFieldKind.month,
                ),
              ],
              save: (body) => repo.issueFeeInvoices(company.id, body),
            ),
          ),
        ]),
        _PortfolioSummary(summary),
        Text(
          'Hizmet faturaları',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        financeRows([
          for (final invoice in invoices)
            ListTile(
              title: Text(
                '${siteNames[invoice.text('site_id')] ?? invoice.text('site_id')} · ${invoice.text('period')}',
              ),
              subtitle: Text(
                '${invoice.text('document_type')} · ${invoice.text('status')}',
              ),
              trailing: Text(invoice.money('total_amount')),
            ),
        ], 'Hizmet faturası yok', emptyHint: '"Hizmet faturası düzenle" ile bir dönemi faturalayın.'),
      ],
    );
  },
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
  const _PortfolioSummary(this.summary);
  final FinanceRecord summary;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Toplam açık alacak · ${summary.money('total_receivables')}'),
      Text('Aylık hizmet bedelleri · ${summary.money('total_monthly_fees')}'),
      financeRows([
        for (final site in summary.rows('sites'))
          ListTile(
            title: Text(site.text('site_name')),
            subtitle: Text(
              '${site.text('units')} bağımsız bölüm · ${site.text('overdue_items')} gecikmiş borç · ${site.text('open_cases')} açık takip',
            ),
            trailing: Text(site.money('open_receivables')),
          ),
      ], 'Portföye bağlı site yok', emptyHint: '"Site bağla" ile şirketin yönettiği siteleri ekleyin.'),
    ],
  );
}
