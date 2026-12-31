import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/platform_env.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/resident_year_statement.dart';
import 'package:sitepulse_domain/domain/repositories/resident_year_statement_repository.dart';

import '../../testing/test_id.dart';
import '../design_system/sp_feedback.dart';

/// "Yıllık ekstre": one card per closed year with the resident's own figures
/// and its PDF. Takes no space until a year has been closed.
class ResidentYearStatements extends StatefulWidget {
  final String unitId;
  final ResidentYearStatementRepository repository;

  const ResidentYearStatements({
    super.key,
    required this.unitId,
    required this.repository,
  });

  @override
  State<ResidentYearStatements> createState() => _ResidentYearStatementsState();
}

class _ResidentYearStatementsState extends State<ResidentYearStatements> {
  late final Future<List<ResidentYearStatement>> _future = widget.repository
      .yearStatements(widget.unitId);

  Future<void> _download(int year) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await widget.repository.yearStatementPdf(
        widget.unitId,
        year,
      );
      final saved = downloadBytes(
        'yillik-ekstre-$year.pdf',
        bytes,
        'application/pdf',
      );
      SpToast.showOn(
        messenger,
        saved
            ? 'Yıllık ekstre indirildi.'
            : 'PDF indirme bu platformda desteklenmiyor.',
        saved ? ToastKind.success : ToastKind.warning,
      );
    } catch (e) {
      SpToast.showOn(
        messenger,
        'Yıllık ekstre PDF alınamadı: ${AppStrings.userErrorMessage(e)}',
        ToastKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ResidentYearStatement>>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return testId(
            'year_statement_error',
            Text(
              'Yıllık ekstre alınamadı: ${AppStrings.userErrorMessage(snap.error!)}',
              style: TextStyle(color: AppColors.dangerText(context)),
            ),
          );
        }
        final statements = snap.data ?? const <ResidentYearStatement>[];
        if (statements.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 14),
            Text(
              'Yıllık ekstre',
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: SpFontSize.title,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              'Yıl sonu bakiyesi, o yılın kapanışındaki tutardır. '
              'Aşağıdaki güncel borç, sonraki tahakkuk ve ödemelerle değişebilir.',
              style: TextStyle(color: AppColors.textSecondary(context)),
            ),
            for (final statement in statements) ...[
              const SizedBox(height: 8),
              _card(context, statement),
            ],
          ],
        );
      },
    );
  }

  Widget _card(BuildContext context, ResidentYearStatement s) {
    final key = '${s.fiscalYear}_${s.debtorType.toLowerCase()}';
    final role = s.debtorType == 'TENANT' ? 'Kiracı' : 'Kat maliki';
    final muted = TextStyle(
      color: AppColors.textSecondary(context),
      fontSize: SpFontSize.body,
    );
    final rows = [
      ('Devreden bakiye', formatTry(s.openingBalance)),
      ('Tahakkuk', formatTry(s.charges)),
      ('Gecikme tazminatı', formatTry(s.lateFees)),
      if (s.adjustments != Decimal.zero) ('Düzeltme', formatTry(s.adjustments)),
      ('Ödenen', formatTry(s.paid)),
      ('Yıl sonu bakiyesi', formatTry(s.closingBalance)),
      if (s.advanceBalance > Decimal.zero)
        ('Avans bakiyesi', formatTry(s.advanceBalance)),
    ];
    return testId(
      'year_statement_$key',
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${s.fiscalYear} · $role · ${s.isFinal ? 'Kesinleşti' : 'Taslak'}',
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: SpFontSize.body,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (!s.isFinal)
              Text('Genel kurul onayına kadar değişebilir.', style: muted),
            const SizedBox(height: 6),
            for (final (label, amount) in rows)
              Row(
                children: [
                  Expanded(child: Text(label, style: muted)),
                  Text(
                    amount,
                    style: muted.copyWith(
                      color: AppColors.textPrimary(context),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            testId(
              'year_statement_pdf_$key',
              OutlinedButton.icon(
                onPressed: () => _download(s.fiscalYear),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: Text('${s.fiscalYear} ekstresini indir (PDF)'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
