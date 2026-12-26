import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:sitepulse/bank_file_picker.dart';
import 'package:sitepulse/platform_env.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';
import 'package:sitepulse_domain/domain/services/opening_csv_parser.dart';

import '../../../../testing/test_id.dart';
import '../widgets/opening_labels.dart';

/// Preview of a CSV of debts and credits (Q6): every row with its error, and
/// nothing is taken while any row is wrong. Pops with the lines.
class OpeningCsvPage extends StatefulWidget {
  const OpeningCsvPage({
    super.key,
    required this.units,
    required this.openingDate,
  });

  final List<OpeningUnit> units;
  final DateTime openingDate;

  @override
  State<OpeningCsvPage> createState() => _OpeningCsvPageState();
}

class _OpeningCsvPageState extends State<OpeningCsvPage> {
  final _text = TextEditingController();
  List<OpeningCsvRow> _rows = const [];

  bool get _usable =>
      _rows.isNotEmpty && _rows.every((row) => row.line != null);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _preview() => setState(
    () => _rows = parseOpeningCsv(
      _text.text,
      units: widget.units,
      openingDate: widget.openingDate,
    ),
  );

  Future<void> _pick() async {
    final file = await pickBankFile(accept: '.csv,.txt');
    if (file == null || !mounted) return;
    _text.text = utf8.decode(file.bytes, allowMalformed: true);
    _preview();
  }

  void _template() {
    final saved = downloadBytes(
      'acilis_bakiyeleri.csv',
      utf8.encode(openingCsvTemplate()),
      'text/csv',
    );
    if (saved) {
      SpToast.success(context, 'Şablon indirildi.');
    } else {
      SpToast.warning(context, 'Bu cihazda dosya indirme desteklenmiyor.');
    }
  }

  Widget _button(String id, IconData icon, String label, VoidCallback onTap) =>
      testId(
        id,
        OutlinedButton.icon(
          key: Key(id),
          icon: Icon(icon),
          label: Text(label),
          onPressed: onTap,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final errors = _rows.where((row) => row.error != null).length;
    return AppFullscreenPage(
      title: 'CSV ile yükle',
      bottomBar: testId(
        'opening_csv_apply',
        FilledButton(
          key: const Key('opening_csv_apply'),
          onPressed: _usable
              ? () =>
                    Navigator.pop(context, [for (final row in _rows) row.line!])
              : null,
          child: const Text('Satırları al'),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Sütunlar: ${openingCsvColumns.join(';')}. Dosyadaki dairelerin '
            'mevcut satırları dosyadakilerle değiştirilir.',
          ),
          const SizedBox(height: AppSpacing.sm),
          _button(
            'opening_csv_file',
            Icons.upload_file_outlined,
            'Dosya seç',
            _pick,
          ),
          const SizedBox(height: AppSpacing.sm),
          _button(
            'opening_csv_template',
            Icons.download_outlined,
            'Şablonu indir',
            _template,
          ),
          const SizedBox(height: AppSpacing.md),
          testId(
            'opening_csv_text',
            TextField(
              key: const Key('opening_csv_text'),
              controller: _text,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'CSV içeriği',
                alignLabelWithHint: true,
              ),
              onChanged: (_) => _preview(),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (_rows.isNotEmpty)
            testId(
              'opening_csv_summary',
              Text(
                errors == 0
                    ? '${_rows.length} satır hazır.'
                    : '$errors satır hatalı; düzeltmeden alınamaz.',
                key: const Key('opening_csv_summary'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          for (final row in _rows)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('Satır ${row.number} · ${row.flat}'),
              subtitle: Text(
                row.error ?? openingLineTitle(row.line!),
                style: row.error == null
                    ? null
                    : TextStyle(color: AppColors.dangerText(context)),
              ),
              trailing: row.line == null
                  ? null
                  : Text(formatTry(row.line!.total)),
            ),
        ],
      ),
    );
  }
}
