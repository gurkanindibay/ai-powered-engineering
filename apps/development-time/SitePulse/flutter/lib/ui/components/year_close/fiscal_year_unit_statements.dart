part of 'fiscal_year_documents.dart';

class _AnnualStatementsPage extends StatelessWidget {
  const _AnnualStatementsPage({
    required this.year,
    required this.repository,
    required this.role,
    required this.canDownload,
    required this.savePdf,
  });

  final int year;
  final FiscalYearDocumentRepository repository;
  final UserRole role;
  final bool canDownload;
  final FiscalYearPdfSaver savePdf;

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Yıllık daire ekstreleri',
    subtitle: '$year',
    child: _FiscalYearData(
      load: () => repository.annualUnitStatements(year),
      buildData: (statements) => Column(
        children: [
          if (statements.isEmpty) const Text('Bu yıl için daire ekstresi yok.'),
          if (statements.isNotEmpty) ...[
            testId(
              'fiscal_year_unit_statements_total',
              ListTile(
                key: const Key('fiscal_year_unit_statements_total'),
                title: const Text('Toplam kapanış bakiyesi'),
                subtitle: Text(
                  formatTry(
                    statements.fold(
                      Decimal.zero,
                      (sum, item) => sum + item.closingBalance,
                    ),
                  ),
                ),
              ),
            ),
            _PdfButton(
              label: 'Tüm daireleri indir (PDF)',
              id: 'fiscal_year_unit_statements_download',
              filename: 'yil-sonu-$year.pdf',
              load: () => repository.yearEndPack(year),
              save: savePdf,
            ),
          ],
          for (final statement in statements)
            ListTile(
              key: ValueKey(statement.unitId),
              title: Text(statement.unitLabel),
              subtitle: Text(
                [
                  if (statement.ownerName case final name?)
                    'Güncel malik: $name',
                  if (statement.tenantName case final name?)
                    'Güncel kiracı: $name',
                  'Kapanış bakiyesi: ${formatTry(statement.closingBalance)}',
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => AppFullscreenPage.push<void>(
                context: context,
                builder: (_) => AppFullscreenPage(
                  title: statement.unitLabel,
                  subtitle: '$year · Yıllık ekstre',
                  child: _FiscalYearData(
                    load: () => canDownload
                        ? repository.annualUnitStatement(year, statement.unitId)
                        : Future.value(statement),
                    buildData: (detail) => _StatementDetail(
                      statement: detail,
                      role: role,
                      download: canDownload
                          ? _PdfButton(
                              label: 'Daire ekstresini indir',
                              id: 'fiscal_year_unit_statement_download',
                              filename: 'daire-${statement.unitId}-$year.pdf',
                              load: () => repository.annualUnitStatementPdf(
                                year,
                                statement.unitId,
                              ),
                              save: savePdf,
                            )
                          : null,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _StatementDetail extends StatelessWidget {
  const _StatementDetail({
    required this.statement,
    required this.role,
    this.download,
  });

  final FiscalYearUnitStatement statement;
  final UserRole role;
  final Widget? download;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SpStatusBadge(
        label: switch (statement.snapshotStatus) {
          'FINAL' => 'Kesinleşti',
          'VOIDED' => 'Geçersiz',
          _ => 'Taslak',
        },
        tone: switch (statement.snapshotStatus) {
          'FINAL' => SpTone.success,
          'VOIDED' => SpTone.danger,
          _ => SpTone.warning,
        },
      ),
      if (statement.snapshotStatus == 'DRAFT')
        const Text(
          'Genel kurul kararına kadar taslaktır; karar kaydedilince kesinleşir.',
        ),
      if (statement.decisionNumber case final number?)
        testId(
          'fiscal_year_statement_decision_link',
          TextButton.icon(
            key: const Key('fiscal_year_statement_decision_link'),
            onPressed: () => AppFullscreenPage.push<void>(
              context: context,
              builder: (_) => FinanceHubPage(
                siteName: '',
                initialSection: FinanceSection.assembly,
                accountant: role == UserRole.accountant,
                readOnly: role == UserRole.auditor,
              ),
            ),
            icon: const Icon(Icons.gavel_outlined, size: 16),
            label: Text('Karar #$number'),
          ),
        ),
      Text(
        '${_dueDateLabel(statement.periodStart)} – '
        '${_dueDateLabel(statement.periodEnd)} · v${statement.snapshotVersion}',
      ),
      ListTile(
        title: const Text('Açılış bakiyesi'),
        subtitle: Text(formatTry(statement.openingBalance)),
      ),
      if (statement.openingCredit > Decimal.zero)
        ListTile(
          title: const Text('Devir alacağı (avans)'),
          subtitle: Text(formatTry(statement.openingCredit)),
        ),
      ListTile(
        title: const Text('Tahakkuk'),
        subtitle: Text(formatTry(statement.accrued)),
      ),
      ListTile(
        title: const Text('Gecikme bedeli'),
        subtitle: Text(formatTry(statement.lateFees)),
      ),
      ListTile(
        title: const Text('Düzeltmeler'),
        subtitle: Text(formatTry(statement.adjustments)),
      ),
      ListTile(
        title: const Text('Ödenen'),
        subtitle: Text(formatTry(statement.paid)),
      ),
      ListTile(
        title: const Text('Kapanış bakiyesi'),
        subtitle: Text(formatTry(statement.closingBalance)),
      ),
      if ((statement.advanceBalance ?? Decimal.zero) > Decimal.zero)
        ListTile(
          title: const Text('Avans bakiyesi'),
          subtitle: Text(formatTry(statement.advanceBalance!)),
        ),
      if (statement.carriedForwardDebts.isNotEmpty)
        Text(
          'Devreden borçlar',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      for (final debt in statement.carriedForwardDebts)
        ListTile(
          title: Text(
            '${periodKeyLabel(debt.period)} · ${formatTry(debt.remaining)}',
          ),
          subtitle: Text('Son ödeme: ${_dueDateLabel(debt.dueDate)}'),
        ),
      ?download,
    ],
  );
}
