import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../../testing/test_id.dart';

/// The debt a transfer would meet on one unit, as far as it is known.
class FlatDebt {
  const FlatDebt._({
    this.debtors = const [],
    this.listed,
    this.loading = false,
    this.failed = false,
  });

  /// Debtors with open debt on the value date; empty when nothing is owed or
  /// no quote is available.
  final List<UnitDebtQuote> debtors;

  /// The listed balance, used only when no quote can be asked for.
  final Decimal? listed;
  final bool loading;
  final bool failed;

  /// A transfer settles one debtor, so the amount is compared per debtor.
  bool matches(Decimal amount) =>
      listed == amount || debtors.any((debtor) => debtor.total == amount);
}

/// Resolves the debt of [flat] from the value-date [quote].
class FlatDebtBuilder extends StatelessWidget {
  const FlatDebtBuilder({
    super.key,
    required this.quote,
    required this.flat,
    required this.builder,
  });

  final Future<ReconciliationDebtQuote?> quote;
  final FlatPaymentStatus flat;
  final Widget Function(BuildContext, FlatDebt) builder;

  @override
  Widget build(BuildContext context) => FutureBuilder<ReconciliationDebtQuote?>(
    future: quote,
    builder: (context, snapshot) {
      final FlatDebt debt;
      if (snapshot.hasError) {
        debt = const FlatDebt._(failed: true);
      } else if (snapshot.connectionState != ConnectionState.done) {
        debt = const FlatDebt._(loading: true);
      } else if (snapshot.data case final data?) {
        debt = FlatDebt._(debtors: data.forUnit(flat.id));
      } else {
        debt = FlatDebt._(listed: flat.amountDue);
      }
      return builder(context, debt);
    },
  );
}

/// The debt with its principal and late fee split. With [paying], also says how
/// much a transfer of that amount would leave unpaid.
class FlatDebtLines extends StatelessWidget {
  const FlatDebtLines({super.key, required this.debt, this.paying});

  final FlatDebt debt;
  final Decimal? paying;

  @override
  Widget build(BuildContext context) {
    final warning = TextStyle(
      fontSize: 12,
      color: AppColors.warningText(context),
      fontWeight: FontWeight.w600,
    );
    final settled = TextStyle(
      fontSize: 12,
      color: AppColors.successText(context),
      fontWeight: FontWeight.w600,
    );
    if (debt.loading) return Text('Borç hesaplanıyor…', style: warning);
    if (debt.failed) {
      return Text(
        'Gecikme tazminatı dahil borç hesaplanamadı.',
        style: warning,
      );
    }
    if (debt.listed case final listed?) {
      return Text(
        'Mevcut Borç: ${formatTry(listed)}',
        style: listed > Decimal.zero ? warning : settled,
      );
    }
    if (debt.debtors.isEmpty) {
      return Text('Mevcut Borç: ${formatTry(Decimal.zero)}', style: settled);
    }
    final several = debt.debtors.length > 1;
    final amount = paying;
    return testId(
      'reconciliation_debt_split',
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final debtor in debt.debtors) ...[
            Text(
              '${several ? '${DebtorType.fromCode(debtor.debtorType).label} · ' : ''}'
              'Mevcut Borç: ${formatTry(debtor.total)}',
              style: warning,
            ),
            Text(
              'Anapara ${formatTry(debtor.principal)} + '
              'gecikme tazminatı ${formatTry(debtor.delayFee)}',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context),
              ),
            ),
          ],
          if (!several && amount != null && amount < debt.debtors.single.total)
            Text(
              'Bu ödeme borcu kapatmaz: '
              '${formatTry(debt.debtors.single.total - amount)} eksik kalır.',
              style: warning,
            ),
        ],
      ),
    );
  }
}

/// The debt of the unit a statement line is already matched to.
class MatchedDebtPanel extends StatelessWidget {
  const MatchedDebtPanel({
    super.key,
    required this.quote,
    required this.unitId,
    required this.paying,
  });

  final Future<ReconciliationDebtQuote?> quote;
  final String unitId;
  final Decimal paying;

  @override
  Widget build(BuildContext context) => FutureBuilder<ReconciliationDebtQuote?>(
    future: quote,
    builder: (context, snapshot) {
      final FlatDebt debt;
      if (snapshot.hasError) {
        debt = const FlatDebt._(failed: true);
      } else if (snapshot.data case final data?) {
        debt = FlatDebt._(debtors: data.forUnit(unitId));
      } else {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: FlatDebtLines(debt: debt, paying: paying),
      );
    },
  );
}

/// The debt and expected allocation of one row of the bulk approval list.
/// [estimate] words the allocation for a given debt, or for the listed balance
/// when no quote can be asked for.
class ImportRowDebt extends StatefulWidget {
  const ImportRowDebt({
    super.key,
    required this.quote,
    required this.unitId,
    required this.paying,
    required this.estimate,
    required this.matchId,
    required this.payerRoles,
    required this.onMove,
    this.movedTo,
  });

  final Future<ReconciliationDebtQuote?> quote;
  final String? unitId;
  final Decimal paying;
  final Widget Function(Decimal? owed) estimate;
  final String matchId;
  final Future<Map<String, String>> payerRoles;

  /// The debtor role the manager chose instead of the sender's.
  final String? movedTo;
  final ValueChanged<String?> onMove;

  static String _role(String debtorType) =>
      debtorType == 'TENANT' ? 'kiracı' : 'kat maliki';

  @override
  State<ImportRowDebt> createState() => _ImportRowDebtState();
}

class _ImportRowDebtState extends State<ImportRowDebt> {
  // Combined once per pair of futures, so a rebuild (for example when the
  // manager toggles the move) does not restart the loading state.
  late Future<(ReconciliationDebtQuote?, Map<String, String>)> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(ImportRowDebt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.quote != widget.quote ||
        oldWidget.payerRoles != widget.payerRoles) {
      _future = _load();
    }
  }

  Future<(ReconciliationDebtQuote?, Map<String, String>)> _load() async =>
      (await widget.quote, await widget.payerRoles);

  @override
  Widget build(BuildContext context) {
    final matchId = widget.matchId;
    final movedTo = widget.movedTo;
    final paying = widget.paying;
    final estimate = widget.estimate;
    final onMove = widget.onMove;
    return FutureBuilder<(ReconciliationDebtQuote?, Map<String, String>)>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const FlatDebtLines(debt: FlatDebt._(failed: true));
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const FlatDebtLines(debt: FlatDebt._(loading: true));
        }
        final id = widget.unitId;
        final (data, roles) = snapshot.data!;
        if (data == null || id == null) return estimate(null);
        final debtors = data.forUnit(id);
        // The same debtor rule as posting: a transfer settles only its
        // payer's role, so the estimate is made against that debt.
        final sender = roles[matchId];
        final role = movedTo ?? sender;
        Decimal owedBy(String? type) => debtors
            .where((d) => d.debtorType == type)
            .fold(Decimal.zero, (sum, d) => sum + d.total);
        final others = [
          for (final d in debtors)
            if (sender != null && d.debtorType != sender) d,
        ];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (role != null)
              estimate(owedBy(role))
            else if (debtors.length <= 1)
              estimate(debtors.isEmpty ? Decimal.zero : debtors.single.total),
            if (debtors.isNotEmpty)
              FlatDebtLines(
                debt: FlatDebt._(debtors: debtors),
                paying: paying,
              ),
            if (sender != null &&
                owedBy(sender) == Decimal.zero &&
                others.isNotEmpty) ...[
              Text(
                'Gönderen ${ImportRowDebt._role(sender)}: '
                '${ImportRowDebt._role(others.first.debtorType)} '
                'borcu kapanmaz, tutar avansa yazılır.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.warningText(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
              testId(
                'import_apply_other_$matchId',
                TextButton(
                  key: Key('import_apply_other_$matchId'),
                  onPressed: () =>
                      onMove(movedTo == null ? others.first.debtorType : null),
                  child: Text(
                    movedTo == null
                        ? '${ImportRowDebt._role(others.first.debtorType)} borcuna işle'
                        : 'Vazgeç: avansa yaz',
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
