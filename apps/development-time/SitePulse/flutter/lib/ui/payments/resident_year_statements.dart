import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/platform_env.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/resident_year_statement.dart';
import 'package:sitepulse_domain/domain/repositories/resident_year_statement_repository.dart';

import '../../testing/test_id.dart';
import '../design_system/sp_feedback.dart';

int? _periodYear(String period) {
  final trimmed = period.trim();
  final iso = RegExp(r'^(\d{4})-').firstMatch(trimmed);
  if (iso != null) return int.tryParse(iso.group(1)!);
  final parts = trimmed.split(RegExp(r'\s+'));
  return parts.length > 1 ? int.tryParse(parts.last) : null;
}

/// A line bridging one closed year's closing balance to the live debt, naming
/// the charges added since the close. Null when the debt did not change.
String? yearStatementBridgeLine(
  ResidentYearStatement statement,
  StatementDebtor? current,
) {
  if (current == null) return null;
  final closing = statement.closingBalance;
  final currentTotal = current.totalOutstanding;
  final delta = currentTotal - closing;
  if (delta == Decimal.zero) return null;
  final afterClose = current.openItems
      .where(
        (item) =>
            (_periodYear(item.period) ?? statement.fiscalYear) >
            statement.fiscalYear,
      )
      .toList();
  final newCharges = afterClose.fold<Decimal>(
    Decimal.zero,
    (sum, item) => sum + item.principalOutstanding,
  );
  final periods = <String>[];
  for (final item in afterClose) {
    final period = item.period.trim();
    if (period.isNotEmpty && !periods.contains(period)) periods.add(period);
  }
  final terms = <({String label, Decimal amount, bool reduction})>[];
  if (newCharges > Decimal.zero) {
    terms.add((
      label: periods.length == 1
          ? '${periods.single} aidatı'
          : 'yeni dönem aidatı',
      amount: newCharges,
      reduction: false,
    ));
  }
  final remainder = delta - newCharges;
  if (remainder > Decimal.zero) {
    final lateFeeIncrease = current.penaltyOutstanding - statement.lateFees;
    terms.add((
      label: remainder == lateFeeIncrease && lateFeeIncrease > Decimal.zero
          ? 'gecikme'
          : 'fark',
      amount: remainder,
      reduction: false,
    ));
  } else if (remainder < Decimal.zero) {
    terms.add((label: 'ödeme/düzeltme', amount: -remainder, reduction: true));
  }
  if (terms.isEmpty) {
    terms.add((
      label: 'değişim',
      amount: delta.abs(),
      reduction: delta < Decimal.zero,
    ));
  }
  final buffer = StringBuffer();
  for (var i = 0; i < terms.length; i++) {
    final term = terms[i];
    if (i > 0) buffer.write(term.reduction ? ' - ' : ' + ');
    if (i == 0 && term.reduction) buffer.write('-');
    buffer.write('${term.label} ${formatTry(term.amount)}');
  }
  return 'Kapanıştan sonra tahsil edilen: $buffer = güncel borç ${formatTry(currentTotal)}';
}

/// "Yıllık ekstre": one card per closed year with the resident's own figures
/// and its PDF. Takes no space until a year has been closed.
class ResidentYearStatements extends StatefulWidget {
  final String unitId;
  final ResidentYearStatementRepository repository;
  final List<StatementDebtor> currentDebtors;

  const ResidentYearStatements({
    super.key,
    required this.unitId,
    required this.repository,
    this.currentDebtors = const [],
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
      final filename = 'yillik-ekstre-$year.pdf';
      final saved = downloadBytes(filename, bytes, 'application/pdf');
      SpToast.showOn(
        messenger,
        saved
            ? '$filename indirildi.'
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

  StatementDebtor? _currentDebtor(ResidentYearStatement statement) {
    final matching = widget.currentDebtors
        .where((debtor) => debtor.debtorType == statement.debtorType)
        .toList();
    if (matching.isEmpty) return null;
    return matching.firstWhere(
      (debtor) => !debtor.isFormer,
      orElse: () => matching.first,
    );
  }

  Widget _card(BuildContext context, ResidentYearStatement s) {
    final key = '${s.fiscalYear}_${s.debtorType.toLowerCase()}';
    final role = s.debtorType == 'TENANT' ? 'Kiracı' : 'Kat maliki';
    final muted = TextStyle(
      color: AppColors.textSecondary(context),
      fontSize: SpFontSize.body,
    );
    final bridge = yearStatementBridgeLine(s, _currentDebtor(s));
    final rows = [
      ('Açılış bakiyesi', formatTry(s.openingBalance)),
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
            if (bridge != null) ...[
              const SizedBox(height: 6),
              testId(
                'year_statement_bridge_$key',
                Text(
                  bridge,
                  style: muted.copyWith(
                    color: AppColors.textPrimary(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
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
