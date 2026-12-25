import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_skeleton.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tonal_button.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_document_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../../platform_env.dart';
import '../../../testing/test_id.dart';
import '../../design_system/sp_feedback.dart';
import '../app_fullscreen_page.dart';
import '../sp_dialog_pages.dart';
import '../audit_labels.dart';

typedef FiscalYearPdfSaver = Future<void> Function(
  String filename,
  List<int> bytes,
);

Future<void> _savePdf(String filename, List<int> bytes) async {
  const mime = 'application/pdf';
  if (kIsWeb) {
    if (!downloadBytes(filename, bytes, mime)) {
      throw StateError('Browser PDF download could not be started');
    }
    return;
  }
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(Uint8List.fromList(bytes), mimeType: mime)],
      fileNameOverrides: [filename],
    ),
  );
}

void _showError(BuildContext context, Object error, StackTrace stackTrace) {
  AppLogger.warn(
    'Fiscal year document request failed',
    tag: 'FiscalYearDocuments',
    error: error,
    stackTrace: stackTrace,
  );
  SpToast.error(context, AppStrings.userErrorMessage(error));
}

/// The server's ISO date as `31.12.2026`.
String _dueDateLabel(String iso) {
  final date = DateTime.tryParse(iso);
  return date == null ? iso : DateFormat('dd.MM.yyyy').format(date);
}

class _PdfButton extends StatefulWidget {
  const _PdfButton({
    required this.label,
    required this.id,
    required this.filename,
    required this.load,
    required this.save,
  });

  final String label;
  final String id;
  final String filename;
  final Future<List<int>> Function() load;
  final FiscalYearPdfSaver save;

  @override
  State<_PdfButton> createState() => _PdfButtonState();
}

class _PdfButtonState extends State<_PdfButton> {
  bool _busy = false;

  Future<void> _download() async {
    setState(() => _busy = true);
    try {
      final bytes = await widget.load();
      if (!mounted) return;
      await widget.save(widget.filename, bytes);
    } catch (error, stackTrace) {
      if (mounted) _showError(context, error, stackTrace);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SpTonalButton(
    id: widget.id,
    icon: Icons.download_outlined,
    label: _busy ? 'PDF hazırlanıyor…' : widget.label,
    onPressed: _busy ? null : _download,
  );
}

/// Actions available for a selected snapshot on the fiscal year page.
class FiscalYearDocuments extends StatelessWidget {
  const FiscalYearDocuments({
    super.key,
    required this.year,
    required this.canReview,
    required this.repository,
    required this.role,
    required this.onAuditChanged,
    this.savePdf = _savePdf,
  });

  final int year;
  final bool canReview;
  final FiscalYearDocumentRepository repository;
  final UserRole role;
  final VoidCallback onAuditChanged;
  final FiscalYearPdfSaver savePdf;

  bool get _canRead => switch (role) {
    UserRole.siteManager || UserRole.auditor || UserRole.accountant => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    if (!_canRead) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          _PdfButton(
            label: 'Yıl sonu dosyasını indir',
            id: 'fiscal_year_pack_download',
            filename: 'yil-sonu-$year.pdf',
            load: () => repository.yearEndPack(year),
            save: savePdf,
          ),
          SpTonalButton(
            id: 'fiscal_year_unit_statements_open',
            label: 'Yıllık daire ekstreleri',
            icon: Icons.list_alt_outlined,
            onPressed: () => AppFullscreenPage.push<void>(
              context: context,
              builder: (_) => _AnnualStatementsPage(
                year: year,
                repository: repository,
                canDownload: role == UserRole.siteManager,
                savePdf: savePdf,
              ),
            ),
          ),
          SpTonalButton(
            id: 'fiscal_year_audit_report_open',
            label: 'Yıl sonu denetim raporu',
            icon: Icons.fact_check_outlined,
            onPressed: () => AppFullscreenPage.push<void>(
              context: context,
              builder: (_) => _AuditReportPage(
                year: year,
                repository: repository,
                savePdf: savePdf,
                onAuditChanged: onAuditChanged,
                canSign: canReview && role == UserRole.auditor,
                canDeclareNoReview: canReview && role == UserRole.siteManager,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fetches once per opened page and supports retry after a request failure.
class _FiscalYearData<T> extends StatefulWidget {
  const _FiscalYearData({required this.load, required this.buildData});

  final Future<T> Function() load;
  final Widget Function(T) buildData;

  @override
  State<_FiscalYearData<T>> createState() => _FiscalYearDataState<T>();
}

class _FiscalYearDataState<T> extends State<_FiscalYearData<T>> {
  late Future<T> _data = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const SpSkeletonList();
      }
      if (snapshot.hasError) {
        return ListTile(
          title: Text(AppStrings.userErrorMessage(snapshot.error)),
          trailing: TextButton(
            onPressed: () => setState(() => _data = widget.load()),
            child: const Text(AppStrings.retry),
          ),
        );
      }
      return widget.buildData(snapshot.requireData);
    },
  );
}

class _AnnualStatementsPage extends StatelessWidget {
  const _AnnualStatementsPage({
    required this.year,
    required this.repository,
    required this.canDownload,
    required this.savePdf,
  });

  final int year;
  final FiscalYearDocumentRepository repository;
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
          for (final statement in statements)
            ListTile(
              key: ValueKey(statement.unitId),
              title: Text(statement.unitLabel),
              subtitle: Text(
                'Kapanış bakiyesi: ${formatTry(statement.closingBalance)}',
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
  const _StatementDetail({required this.statement, this.download});

  final FiscalYearUnitStatement statement;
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
      Text(
        '${statement.periodStart} – ${statement.periodEnd} · v${statement.snapshotVersion}',
      ),
      ListTile(
        title: const Text('Açılış bakiyesi'),
        subtitle: Text(formatTry(statement.openingBalance)),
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
      if (statement.carriedForwardDebts.isNotEmpty)
        Text(
          'Devreden borçlar',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      for (final debt in statement.carriedForwardDebts)
        ListTile(
          title: Text('${debt.period} · ${formatTry(debt.remaining)}'),
          subtitle: Text('Son ödeme: ${_dueDateLabel(debt.dueDate)}'),
        ),
      ?download,
    ],
  );
}

class _AuditReportPage extends StatefulWidget {
  const _AuditReportPage({
    required this.year,
    required this.repository,
    required this.savePdf,
    required this.canSign,
    required this.canDeclareNoReview,
    required this.onAuditChanged,
  });

  final int year;
  final FiscalYearDocumentRepository repository;
  final FiscalYearPdfSaver savePdf;
  final bool canSign;
  final bool canDeclareNoReview;
  final VoidCallback onAuditChanged;

  @override
  State<_AuditReportPage> createState() => _AuditReportPageState();
}

class _AuditReportPageState extends State<_AuditReportPage> {
  FiscalYearAuditReport? _submitted;

  Future<void> _sign(FiscalYearAuditReport current) async {
    final result = await AppFullscreenPage.push<FiscalYearAuditReport>(
      context: context,
      builder: (_) => _AuditSignaturePage(
        report: current,
        initialSummary: current.summary,
        noIndependentReview: widget.canDeclareNoReview,
        submit: ({vote, summary, dissentNote, noIndependentReview = false}) =>
            widget.repository.signAuditReport(
              widget.year,
              vote: vote,
              summary: summary,
              dissentNote: dissentNote,
              noIndependentReview: noIndependentReview,
            ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _submitted = result);
    widget.onAuditChanged();
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Yıl sonu denetim raporu',
    subtitle: '${widget.year}',
    child: _FiscalYearData(
      load: () => widget.repository.auditReport(widget.year),
      buildData: (original) {
        final report = _submitted ?? original;
        final signed = report.status == 'SIGNED';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SpStatusBadge(
              label: signed ? 'İmzalandı' : 'İmza bekliyor',
              tone: signed ? SpTone.success : SpTone.warning,
            ),
            Text('Sürüm ${report.snapshotVersion}'),
            if (report.noIndependentReview)
              const Text('Bağımsız denetim yapılmadı.'),
            _AuditFigures(report: report),
            if (report.summary case final summary?)
              ListTile(
                title: const Text('Denetim özeti'),
                subtitle: Text(summary),
              ),
            for (final finding in report.findings)
              ListTile(
                title: Text(yearFindingLabel(finding.checkId, finding.message)),
                subtitle: Text(
                  finding.resolved
                      ? 'Çözüldü'
                      : finding.blocking
                      ? 'İmzayı engelliyor'
                      : 'Açık bulgu',
                ),
              ),
            for (final signature in report.signatures)
              ListTile(
                title: Text(signature.signerName),
                subtitle: Text(
                  [
                    'Denetçi',
                    signature.vote == FiscalYearAuditVote.approve
                        ? 'Onay'
                        : 'Karşı oy · ${signature.dissentNote ?? ''}',
                    if (signature.signedAt case final signedAt?)
                      DateFormat('dd.MM.yyyy HH:mm').format(signedAt.toLocal()),
                  ].join(' · '),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                _PdfButton(
                  label: 'Denetim raporunu indir',
                  id: 'fiscal_year_audit_report_download',
                  filename: 'denetim-raporu-${widget.year}.pdf',
                  load: () => widget.repository.auditReportPdf(widget.year),
                  save: widget.savePdf,
                ),
                if (!signed && (widget.canSign || widget.canDeclareNoReview))
                  SpTonalButton(
                    id: 'fiscal_year_audit_review',
                    label: widget.canSign
                        ? 'İmzala'
                        : 'Bağımsız denetim yapılmadı',
                    icon: Icons.draw_outlined,
                    onPressed: () => _sign(report),
                  ),
              ],
            ),
          ],
        );
      },
    ),
  );
}

/// The figures and open findings the auditor signs against.
class _AuditFigures extends StatelessWidget {
  const _AuditFigures({required this.report});

  final FiscalYearAuditReport report;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (report.figures case final figures?)
        for (final (label, value) in [
          ('Toplam gelir', formatTry(figures.totalIncome)),
          ('Toplam gider', formatTry(figures.totalExpense)),
          ('Net fark', formatTry(figures.netResult)),
          ('Yedek akçe bakiyesi', formatTry(figures.reserveBalance)),
          ('Daire alacakları', formatTry(figures.receivables)),
          ('Borçlu daire sayısı', '${figures.debtorCount}'),
        ])
          ListTile(dense: true, title: Text(label), trailing: Text(value)),
      for (final finding in report.openFindings)
        ListTile(
          dense: true,
          leading: const Icon(Icons.flag_outlined),
          title: Text(finding),
        ),
    ],
  );
}

class _AuditSignaturePage extends StatefulWidget {
  const _AuditSignaturePage({
    required this.report,
    required this.initialSummary,
    required this.noIndependentReview,
    required this.submit,
  });

  final FiscalYearAuditReport report;
  final String? initialSummary;
  final bool noIndependentReview;
  final Future<FiscalYearAuditReport> Function({
    FiscalYearAuditVote? vote,
    String? summary,
    String? dissentNote,
    bool noIndependentReview,
  })
  submit;

  @override
  State<_AuditSignaturePage> createState() => _AuditSignaturePageState();
}

class _AuditSignaturePageState extends State<_AuditSignaturePage> {
  final _form = GlobalKey<FormState>();
  late final _summary = TextEditingController(text: widget.initialSummary);
  final _dissent = TextEditingController();
  FiscalYearAuditVote _vote = FiscalYearAuditVote.approve;
  bool _submitting = false;

  @override
  void dispose() {
    _summary.dispose();
    _dissent.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final confirmed = await showSpConfirmDialog(
      context,
      title: widget.noIndependentReview ? 'Kayıt onayı' : 'İmza onayı',
      message: widget.noIndependentReview
          ? 'Bağımsız denetim yapılmadığı kalıcı olarak kaydedilecek.'
          : 'İmzanız ve oyunuz denetim raporuna kaydedilecek.',
      confirmLabel: widget.noIndependentReview ? 'Kaydet' : 'İmzala',
    );
    if (!confirmed || !mounted) return;
    setState(() => _submitting = true);
    try {
      final summary = _summary.text.trim();
      final dissent = _dissent.text.trim();
      final report = await widget.submit(
        vote: widget.noIndependentReview ? null : _vote,
        summary: summary.isEmpty ? null : summary,
        dissentNote: _vote == FiscalYearAuditVote.dissent ? dissent : null,
        noIndependentReview: widget.noIndependentReview,
      );
      if (mounted) Navigator.pop(context, report);
    } catch (error, stackTrace) {
      if (mounted) _showError(context, error, stackTrace);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_submitting,
    child: AppFullscreenPage(
      title: widget.noIndependentReview
          ? 'Bağımsız denetim yapılmadı'
          : 'Denetim raporunu imzala',
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          testId(
            'fiscal_year_audit_submit',
            FilledButton(
              key: const Key('fiscal_year_audit_submit'),
              onPressed: _submitting ? null : _submit,
              child: Text(
                widget.noIndependentReview ? 'Kaydet' : 'İmzayı gönder',
              ),
            ),
          ),
        ],
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _AuditFigures(report: widget.report),
            const SizedBox(height: AppSpacing.md),
            if (widget.noIndependentReview)
              const Text(
                'Bu kayıt yalnızca yıl için atanmış denetçi yoksa yapılabilir.',
              )
            else
              DropdownButtonFormField<FiscalYearAuditVote>(
                initialValue: _vote,
                decoration: const InputDecoration(labelText: 'Oy'),
                items: const [
                  DropdownMenuItem(
                    value: FiscalYearAuditVote.approve,
                    child: Text('Onay'),
                  ),
                  DropdownMenuItem(
                    value: FiscalYearAuditVote.dissent,
                    child: Text('Karşı oy'),
                  ),
                ],
                onChanged: _submitting
                    ? null
                    : (vote) => setState(() => _vote = vote!),
              ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _summary,
              enabled: !_submitting,
              decoration: const InputDecoration(
                labelText: 'Denetim özeti (isteğe bağlı)',
              ),
              maxLines: 3,
            ),
            if (_vote == FiscalYearAuditVote.dissent) ...[
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _dissent,
                enabled: !_submitting,
                decoration: const InputDecoration(
                  labelText: 'Karşı oy gerekçesi (zorunlu)',
                ),
                maxLines: 3,
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Karşı oy gerekçesini girin.'
                    : null,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class FiscalYearSettingsPage extends StatelessWidget {
  const FiscalYearSettingsPage({super.key, required this.repository});

  final FiscalYearDocumentRepository repository;

  static Widget entryButton(
    BuildContext context,
    FiscalYearDocumentRepository repository,
  ) => testId(
    'fiscal_year_settings_open',
    IconButton(
      key: const Key('fiscal_year_settings_open'),
      icon: const Icon(Icons.settings_outlined),
      tooltip: 'Mali yıl ayarları',
      onPressed: () => AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => FiscalYearSettingsPage(repository: repository),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Mali yıl ayarları',
    child: _FiscalYearData(
      load: repository.fiscalYearSettings,
      buildData: (settings) => _FiscalYearSettingsForm(
        repository: repository,
        initialSettings: settings,
      ),
    ),
  );
}

class _FiscalYearSettingsForm extends StatefulWidget {
  const _FiscalYearSettingsForm({
    required this.repository,
    required this.initialSettings,
  });

  final FiscalYearDocumentRepository repository;
  final FiscalYearSettings initialSettings;

  @override
  State<_FiscalYearSettingsForm> createState() =>
      _FiscalYearSettingsFormState();
}

class _FiscalYearSettingsFormState extends State<_FiscalYearSettingsForm> {
  late FiscalYearSettings _settings = widget.initialSettings;
  late int _month = _settings.startMonth;
  bool? _unanimity;
  bool _busy = false;

  Future<void> _save(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) SpToast.success(context, 'Ayar kaydedildi.');
    } catch (error, stackTrace) {
      if (mounted) _showError(context, error, stackTrace);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static const _months = [
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık',
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListTile(
        title: const Text('Mali yıl başlangıç ayı'),
        subtitle: Text(_months[_month - 1]),
        trailing: const Icon(Icons.chevron_right),
        enabled: !_busy,
        onTap: () async {
          final month = await showSpSelection<int>(
            context: context,
            title: 'Başlangıç ayı',
            options: List.generate(12, (index) => index + 1),
            labelOf: (month) => _months[month - 1],
            selected: _month,
          );
          if (mounted && month != null) setState(() => _month = month);
        },
      ),
      if (_settings.effectiveOn case final effectiveOn?)
        Text('Yürürlük tarihi: $effectiveOn'),
      FilledButton(
        onPressed: _busy || _month == _settings.startMonth
            ? null
            : () => _save(() async {
                _settings = await widget.repository.updateFiscalYearSettings(
                  _month,
                );
                _month = _settings.startMonth;
              }),
        child: const Text('Başlangıç ayını kaydet'),
      ),
      const SizedBox(height: AppSpacing.lg),
      DropdownButtonFormField<bool>(
        initialValue: _unanimity,
        decoration: const InputDecoration(
          labelText: 'Denetim kurulu imza kuralı',
        ),
        items: const [
          DropdownMenuItem(value: false, child: Text('Çoğunluk')),
          DropdownMenuItem(value: true, child: Text('Oy birliği')),
        ],
        onChanged: _busy ? null : (value) => setState(() => _unanimity = value),
      ),
      const SizedBox(height: AppSpacing.sm),
      FilledButton(
        onPressed: _busy || _unanimity == null
            ? null
            : () => _save(() async {
                _unanimity = await widget.repository.updateAuditBoardSettings(
                  _unanimity!,
                );
              }),
        child: const Text('İmza kuralını kaydet'),
      ),
    ],
  );
}
