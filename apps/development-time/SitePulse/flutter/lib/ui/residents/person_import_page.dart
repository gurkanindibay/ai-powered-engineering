import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/bank_file_picker.dart';
import 'package:sitepulse/person_import_xlsx.dart';
import 'package:sitepulse/platform_env.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'activation_status.dart';

/// Registers many owners from a CSV file (person module F8). The file is checked
/// first (a dry run that changes nothing); the import button is enabled only after
/// checking the exact text, and commits valid rows while leaving invalid rows visible.
/// Pops with `true` when rows were registered, however the page is left.
class PersonImportPage extends StatefulWidget {
  final PersonDirectoryGateway? api;

  const PersonImportPage({super.key, this.api});

  /// The template: the header and one example row, with a BOM so spreadsheets read
  /// Turkish letters.
  static String template() => '﻿${personImportColumns.join(';')}\n'
      'A Blok;12;3;Ayşe Yılmaz;ayse@ornek.com;0532 123 45 67;24;1.250,00;evet;;;\n';

  @override
  State<PersonImportPage> createState() => _PersonImportPageState();
}

class _PersonImportPageState extends State<PersonImportPage> {
  final _text = TextEditingController();
  ImportReport? _report;
  String? _checkedText;
  String? _fileName;
  bool _busy = false;

  /// Stays true once a commit saved rows, even if a later check replaces the report.
  bool _saved = false;
  final _summaryKey = GlobalKey();

  void _close() => Navigator.pop(context, _saved ? true : null);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _canCommit =>
      !_busy &&
      _report != null &&
      _report!.dryRun &&
      _report!.invalid < _report!.total &&
      _checkedText == _text.text;

  void _downloadTemplate() {
    final saved = downloadBytes('kisi_sablonu.csv', utf8.encode(PersonImportPage.template()), 'text/csv');
    ScaffoldMessenger.of(context).showSnackBar(spSnackBar(
      kind: saved ? ToastKind.success : ToastKind.warning,
      content: Text(saved ? 'Şablon indirildi.' : 'Bu cihazda dosya indirme desteklenmiyor; sütunları aşağıdan kopyalayın.'),
    ));
  }

  void _downloadXlsxTemplate() {
    final saved = downloadBytes(PersonImportXlsx.templateFileName, PersonImportXlsx.buildTemplate(), PersonImportXlsx.templateMime);
    ScaffoldMessenger.of(context).showSnackBar(spSnackBar(
      kind: saved ? ToastKind.success : ToastKind.warning,
      content: Text(saved ? 'Excel şablonu indirildi.' : 'Bu cihazda dosya indirme desteklenmiyor.'),
    ));
  }

  Future<void> _pickFile() async {
    final file = await pickBankFile(accept: '.xlsx,.csv,.txt');
    if (file == null || !mounted) return;
    String text;
    if (PersonImportXlsx.isXlsx(file.name)) {
      try {
        text = PersonImportXlsx.toCsv(file.bytes);
      } on FormatException catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(spSnackBar(kind: ToastKind.error, content: Text(AppStrings.userErrorMessage(e))));
        return;
      }
    } else {
      text = utf8.decode(file.bytes, allowMalformed: true);
    }
    setState(() {
      _fileName = file.name;
      _text.text = text;
      _report = null;
    });
  }

  Future<void> _run({required bool dryRun}) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final text = _text.text;
    setState(() => _busy = true);
    try {
      final api = widget.api ?? RepositoryRegistry.personDirectory();
      final report = await api.importCsv(text, dryRun: dryRun);
      if (!mounted) return;
      setState(() {
        _report = report;
        _checkedText = text;
        if (report.committed && report.created > 0) _saved = true;
      });
      if (dryRun) return;
      if (report.invalid == 0) {
        messenger.showSnackBar(spSnackBar(
          kind: ToastKind.success,
          content: Text('${report.created} kayıt eklendi; etkinleştirme bağlantıları gönderildi.'),
        ));
        if (report.committed) navigator.pop(true);
        return;
      }
      // No toast: it would cover the rejected rows. Bring the result card into view instead.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final summary = _summaryKey.currentContext;
        if (summary != null && summary.mounted) Scrollable.ensureVisible(summary);
      });
    } on ApiException catch (e) {
      messenger.showSnackBar(spSnackBar(kind: ToastKind.error, content: Text(AppStrings.userErrorMessage(e))));
    } catch (_) {
      messenger.showSnackBar(spSnackBar(kind: ToastKind.error, content: const Text('Dosya gönderilemedi. Tekrar deneyin.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    // The header arrow and the system back button must both report saved rows.
    return PopScope(
      canPop: !_saved,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: _page(context, report),
    );
  }

  Widget _page(BuildContext context, ImportReport? report) {
    return AppFullscreenPage(
      leading: IconButton(
        icon: Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textPrimary(context), size: 20),
        tooltip: AppStrings.back,
        onPressed: _close,
      ),
      bottomBar: _saved
          ? AppFullscreenPage.buildBottomBar(context: context, children: [
              testId('person_import_done_btn', FilledButton(
                key: const Key('person_import_done_btn'),
                onPressed: _busy ? null : _close,
                child: const Text('Kişilere dön'),
              )),
            ])
          : null,
      title: 'Kişileri içe aktar',
      subtitle: 'Excel veya CSV dosyasından malik ve kiracı kaydı',
      icon: const Icon(Icons.upload_file_outlined),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SpGuidanceCard(
            icon: Icons.checklist_rounded,
            title: 'Nasıl çalışır?',
            message: '1. Şablonu indirip doldurun (sütun adlarını değiştirmeyin).\n'
                '2. Excel (.xlsx) veya CSV dosyasını seçin ya da içeriği yapıştırın.\n'
                '3. "Kontrol et" hiçbir şeyi kaydetmez, her satırın hatasını gösterir.\n'
                '4. "İçe aktar" geçerli satırları kaydeder; hatalı satırlar nedenleriyle görünür kalır.',
          ),
          const SizedBox(height: AppSpacing.sm),
          testId(
            'person_import_account_notice',
            const SpGuidanceCard(
              key: Key('person_import_account_notice'),
              icon: Icons.mark_email_read_outlined,
              title: 'Hesap ve davet bilgilendirmesi',
              message:
                  'İçe aktarma işlemi, listedeki kişiler için otomatik kullanıcı hesabı '
                  'oluşturur ve e-posta ile etkinleştirme bağlantısı gönderir. '
                  'Henüz tanımlı olmayan dairelere ait satırlar kontrol adımında işaretlenir.',
              tone: SpTone.info,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              testId('person_import_template_btn', OutlinedButton.icon(
                key: const Key('person_import_template_btn'),
                onPressed: _downloadTemplate,
                icon: const Icon(Icons.download_outlined, size: 16),
                label: const Text('CSV şablonu'),
              )),
              testId('person_import_template_xlsx_btn', OutlinedButton.icon(
                key: const Key('person_import_template_xlsx_btn'),
                onPressed: _downloadXlsxTemplate,
                icon: const Icon(Icons.table_chart_outlined, size: 16),
                label: const Text('Excel şablonu'),
              )),
              testId('person_import_pick_btn', OutlinedButton.icon(
                key: const Key('person_import_pick_btn'),
                onPressed: _busy ? null : _pickFile,
                icon: const Icon(Icons.attach_file, size: 16),
                label: Text(_fileName ?? 'Dosya seç'),
              ), label: _fileName == null ? 'CSV dosyası seç' : 'Seçilen dosya: $_fileName'),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          testId('person_import_text', TextFormField(
            textInputAction: TextInputAction.newline,
            key: const Key('person_import_text'),
            controller: _text,
            minLines: 4,
            maxLines: 10,
            onChanged: (_) => setState(() {}),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
            decoration: InputDecoration(
              labelText: 'CSV içeriği',
              helperText:
                  'Sütunlar: block (Blok), unit_no (Daire No), floor (Kat), '
                  'owner_full_name (Malik Ad Soyad), owner_email (Malik E-posta), '
                  'owner_phone (Malik Telefon), land_share (Arsa Payı), '
                  'monthly_dues (Aylık Aidat), is_resident (Sakin mi? evet/hayır).\n'
                  'Zorunlu: block (Blok), unit_no (Daire No), '
                  'owner_full_name (Malik Ad Soyad), owner_email (Malik E-posta) '
                  '(etkinleştirme daveti e-postayla gönderilir). Telefon isteğe bağlıdır.',
              helperMaxLines: 8,
              alignLabelWithHint: true,
            ),
          )),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: testId('person_import_check_btn', OutlinedButton(
                  key: const Key('person_import_check_btn'),
                  onPressed: _busy || _text.text.trim().isEmpty ? null : () => _run(dryRun: true),
                  child: Text(_busy ? 'Gönderiliyor…' : 'Kontrol et'),
                )),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: testId('person_import_commit_btn', FilledButton(
                  key: const Key('person_import_commit_btn'),
                  onPressed: _canCommit ? () => _run(dryRun: false) : null,
                  child: Text(report != null && report.dryRun && report.invalid == 0
                      ? 'İçe aktar (${report.total} kayıt)'
                      : report != null && report.dryRun && report.invalid < report.total
                          ? 'Geçerli ${report.total - report.invalid} kaydı içe aktar'
                          : 'İçe aktar'),
                ), label: 'İçe aktar; önce kontrol edilmeli'),
              ),
            ],
          ),
          if (report != null) ...[
            const SizedBox(height: AppSpacing.lg),
            KeyedSubtree(
              key: _summaryKey,
              child: testId(
              'person_import_summary',
              _summary(report),
              label: report.committed
                  ? '${report.created} / ${report.total} kayıt eklendi; ${report.invalid} satır hatalı.'
                  : report.invalid == 0
                      ? '${report.total} satır kaydedilmeye hazır.'
                      : '${report.invalid} satırda hata var.',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final row in report.rows)
              if (!row.ok || row.warnings.isNotEmpty || report.committed) _RowResult(row: row),
          ],
        ],
      ),
    );
  }

  Widget _summary(ImportReport report) {
    if (report.committed) {
      return SpGuidanceCard(
        icon: Icons.task_alt,
        title: '${report.created} / ${report.total} kayıt eklendi',
        message: report.invalid == 0
            ? 'Tüm satırlar kaydedildi.'
            : '${report.invalid} satır kayıt sırasında reddedildi; aşağıda nedenleri var. '
                'Bu satırları düzeltip yeniden kontrol edebilir veya listeye dönebilirsiniz.',
        tone: report.created > 0 ? SpTone.success : SpTone.danger,
      );
    }
    if (report.invalid > 0) {
      return SpGuidanceCard(
        icon: Icons.error_outline,
        title: '${report.invalid} satırda hata var',
        message: !report.dryRun || report.invalid >= report.total
            ? 'Hiçbir kayıt yapılmadı. Hataları düzeltip yeniden kontrol edin.'
            : _checkedText != _text.text
                ? 'İçerik değişti; yeniden kontrol edin.'
                : '${report.invalid} satır hatalı. Geçerli ${report.total - report.invalid} satırı şimdi içe aktarabilir '
                    'veya dosyayı düzeltip yeniden kontrol edebilirsiniz.',
        tone: SpTone.danger,
      );
    }
    return SpGuidanceCard(
      icon: Icons.fact_check_outlined,
      title: '${report.total} satır kaydedilmeye hazır',
      message: _checkedText == _text.text
          ? 'Kontrol tamam. "İçe aktar" ile kaydedin.'
          : 'İçerik değişti; yeniden kontrol edin.',
      tone: SpTone.success,
    );
  }
}

class _RowResult extends StatefulWidget {
  final ImportRowResult row;

  const _RowResult({required this.row});

  @override
  State<_RowResult> createState() => _RowResultState();
}

class _RowResultState extends State<_RowResult> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final tone = !row.ok ? SpTone.danger : (row.warnings.isNotEmpty ? SpTone.warning : SpTone.success);
    final where = row.unitNo != null && row.block.isNotEmpty
        ? unitLabel(row.block, row.unitNo!)
        : [row.block, if (row.unitNo != null) 'Daire ${row.unitNo}'].where((v) => v.isNotEmpty).join(' • ');
    final lines = [
      ...row.errors,
      ...row.warnings.map(registrationWarningMessage),
      if (_expanded) ...row.details,
    ];
    // The label reads what the row shows, so expanding it adds the details.
    final label = '${row.line}. satır, $where, ${row.ownerName}, '
        '${[if (row.ok) 'hata yok', ...lines].join(', ')}';
    final visual = ExcludeSemantics(
      child: ListTile(
        key: Key('person_import_row_${row.line}'),
        contentPadding: EdgeInsets.zero,
        leading: SpStatusBadge(label: '${row.line}. satır', tone: tone),
        title: Text([where, row.ownerName].where((v) => v.isNotEmpty).join(' — ')),
        subtitle: lines.isEmpty
            ? Text(row.activation == 'SENT' ? 'Kaydedildi, bağlantı gönderildi.' : 'Kaydedildi.')
            : Text(lines.join('\n')),
      ),
    );
    // testId labels the node in E2E builds only; screen readers need it too.
    final tile = testId(
      'person_import_row_${row.line}',
      kE2E ? visual : Semantics(container: true, label: label, child: visual),
      label: label,
    );
    if (row.details.isEmpty) return tile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tile,
        Align(
          alignment: Alignment.centerRight,
          child: testId(
            'person_import_row_${row.line}_details',
            TextButton(
              key: Key('person_import_row_${row.line}_details'),
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(_expanded ? 'Ayrıntıları gizle' : 'Ayrıntılar'),
            ),
          ),
        ),
      ],
    );
  }
}
