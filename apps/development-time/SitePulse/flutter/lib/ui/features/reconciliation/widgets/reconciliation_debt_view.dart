import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';

import '../../../../testing/test_id.dart';
import 'reconciliation_batch_debt.dart';

export 'reconciliation_batch_debt.dart';

String _debtorRoleLabel(String debtorType) =>
    debtorType == 'TENANT' ? 'kiracı' : 'kat maliki';

/// Returns the payer name to display on a statement line and, when the bank
/// sender differs from the unit's listed occupant, returns [occupant]
/// separately so neither is mistaken for the other.
({String? payer, String? occupant}) reconciliationPayerNames(
  ReconciliationQueueItem item,
) {
  final sender = item.transaction.senderName?.trim();
  final resident = item.matchedResidentName?.trim();
  final hasSender = sender != null && sender.isNotEmpty;
  final hasResident = resident != null && resident.isNotEmpty;
  if (!hasSender) {
    return (payer: hasResident ? resident : null, occupant: null);
  }
  final differs = hasResident && foldTurkish(sender) != foldTurkish(resident);
  return (payer: sender, occupant: differs ? resident : null);
}

/// Client-side estimate of how a matched transfer will be applied to [owed],
/// the debt on its value date, or else the listed `outstandingBalance`
/// (server-side allocation is authoritative when the payment is posted).
String describeReconciliationAllocation(
  ReconciliationQueueItem item, {
  Decimal? owed,
}) {
  final amount = item.transaction.amount;
  final balance = owed ?? item.outstandingBalance;
  if (balance == null || balance <= Decimal.zero) {
    return 'Avans / peşin ödeme';
  }
  if (amount == balance) {
    return 'Borcun tamamı (${formatTry(balance)})';
  }
  if (amount > balance) {
    return '${formatTry(balance)} borç + ${formatTry(amount - balance)} avans';
  }
  return 'Kısmi ödeme (${formatTry(balance)} borçtan)';
}

/// True when the sender cannot settle the quoted debt on the unit.
bool hasSenderDebtorMismatch({
  required ReconciliationDebtQuote? quote,
  required Map<String, ReconciliationPayer> payerRoles,
  required String? unitId,
  required String? matchId,
}) {
  if (quote == null || unitId == null || matchId == null) return false;
  final sender = payerRoles[matchId];
  if (sender == null) return false;
  final debtors = quote.forUnit(unitId);
  if (!sender.hasPayableDebt) return debtors.isNotEmpty;
  final senderOwed = debtors
      .where((d) => d.debtorType == sender.role)
      .fold(Decimal.zero, (sum, d) => sum + d.total);
  if (senderOwed != Decimal.zero) return false;
  return debtors.any((d) => d.debtorType != sender.role);
}

/// The amount this sender or an explicit role assignment can actually settle.
Decimal? reconciliationPayableDebt(
  ReconciliationPayer? sender,
  String? movedTo,
  List<UnitDebtQuote> debtors, {
  bool afterEarlierLines = false,
}) {
  // Earlier lines of the batch are not in the server's figure, so it cannot
  // exceed what [debtors] still owe after them.
  Decimal capped(Decimal amount, String? role) {
    if (!afterEarlierLines) return amount;
    final left = debtors
        .where((debt) => debt.debtorType == role)
        .fold<Decimal>(Decimal.zero, (sum, debt) => sum + debt.total);
    return amount < left ? amount : left;
  }

  if (movedTo != null) {
    final amount = sender?.assignmentDebts?[movedTo];
    if (amount != null) return capped(amount, movedTo);
  } else if (sender?.payableDebt case final amount?) {
    return capped(amount, sender?.role);
  } else if (sender?.hasPayableDebt == false) {
    return Decimal.zero;
  }
  final role = movedTo ?? sender?.role;
  if (role == null) return null;
  return debtors
      .where((debt) => debt.debtorType == role)
      .fold<Decimal>(Decimal.zero, (sum, debt) => sum + debt.total);
}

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

class _SenderDebtorNotice extends StatelessWidget {
  const _SenderDebtorNotice({
    required this.senderRole,
    required this.otherRole,
    required this.movedTo,
    required this.matchId,
    required this.actionIdPrefix,
    this.onMove,
  });

  final String senderRole;
  final String otherRole;
  final String? movedTo;
  final String matchId;
  final String actionIdPrefix;
  final ValueChanged<String?>? onMove;

  @override
  Widget build(BuildContext context) {
    final senderLabel = _debtorRoleLabel(senderRole);
    final otherLabel = _debtorRoleLabel(otherRole);
    final isMoved = movedTo != null;
    final message = isMoved
        ? 'Gönderen $senderLabel: ödeme ${_debtorRoleLabel(movedTo!)} borcuna işlenecek.'
        : senderRole == otherRole
        ? 'Gönderenin ödenebilir borcu yok. Diğer borç kapanmaz, tutar avansa yazılır.'
        : 'Gönderen $senderLabel: $otherLabel borcu kapanmaz, tutar avansa yazılır.';
    final style = TextStyle(
      fontSize: 12,
      color: isMoved
          ? AppColors.primaryText(context)
          : AppColors.warningText(context),
      fontWeight: FontWeight.w600,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: style),
        if (onMove != null)
          testId(
            '$actionIdPrefix$matchId',
            TextButton(
              key: Key('$actionIdPrefix$matchId'),
              onPressed: () => onMove!(isMoved ? null : otherRole),
              child: Text(
                isMoved ? 'Vazgeç: avansa yaz' : '$otherLabel borcuna işle',
              ),
            ),
          ),
      ],
    );
  }
}

/// The debt of the unit a statement line is matched to, along with the
/// sender-role / advance warning when the sender has no open debt on the unit.
class MatchedDebtPanel extends StatefulWidget {
  const MatchedDebtPanel({
    super.key,
    required this.quote,
    required this.unitId,
    required this.paying,
    this.matchId,
    this.payerRoles,
    this.movedTo,
    this.onMove,
    this.estimate,
    this.listedFallback,
    this.topPadding = AppSpacing.sm,
    this.actionIdPrefix = 'reconciliation_apply_other_',
    this.earlier = const [],
  });

  /// Lines of the same batch that post before this one.
  final List<EarlierLine> earlier;

  final Future<ReconciliationDebtQuote?> quote;
  final String unitId;
  final Decimal paying;
  final String? matchId;
  final Future<Map<String, ReconciliationPayer>>? payerRoles;
  final String? movedTo;
  final ValueChanged<String?>? onMove;
  final Widget Function(Decimal? owed)? estimate;
  final Decimal? listedFallback;
  final double topPadding;
  final String actionIdPrefix;

  @override
  State<MatchedDebtPanel> createState() => _MatchedDebtPanelState();
}

class _MatchedDebtPanelState extends State<MatchedDebtPanel> {
  late Future<(ReconciliationDebtQuote?, Map<String, ReconciliationPayer>)> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(MatchedDebtPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.quote != widget.quote ||
        oldWidget.payerRoles != widget.payerRoles) {
      _future = _load();
    }
  }

  Future<(ReconciliationDebtQuote?, Map<String, ReconciliationPayer>)> _load() async {
    final rolesFuture =
        (widget.payerRoles ?? Future.value(const <String, ReconciliationPayer>{}))
            .catchError((_, _) => const <String, ReconciliationPayer>{});
    return (await widget.quote, await rolesFuture);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(ReconciliationDebtQuote?, Map<String, ReconciliationPayer>)>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Padding(
            padding: EdgeInsets.only(top: widget.topPadding),
            child: const FlatDebtLines(debt: FlatDebt._(failed: true)),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          if (widget.listedFallback != null) {
            return Padding(
              padding: EdgeInsets.only(top: widget.topPadding),
              child: const FlatDebtLines(debt: FlatDebt._(loading: true)),
            );
          }
          return const SizedBox.shrink();
        }
        final (data, roles) = snapshot.data!;
        final matchId = widget.matchId;
        final sender = matchId == null ? null : roles[matchId];
        final serverDebtors = sender?.debtors;
        if (data == null && serverDebtors == null) {
          if (widget.listedFallback case final listed?) {
            return Padding(
              padding: EdgeInsets.only(top: widget.topPadding),
              child: FlatDebtLines(
                debt: FlatDebt._(listed: listed),
                paying: widget.paying,
              ),
            );
          }
          return const SizedBox.shrink();
        }
        final debtors =
            serverDebtors ??
            debtorsAfter(
              data!.forUnit(widget.unitId),
              widget.earlier,
              roles,
            );
        final movedTo = widget.movedTo;
        final payable = reconciliationPayableDebt(
          sender,
          movedTo,
          debtors,
          afterEarlierLines: serverDebtors == null && widget.earlier.isNotEmpty,
        );
        final others = [
          for (final d in debtors)
            if (sender != null && d.debtorType != sender.role) d,
        ];
        final showWarning = hasSenderDebtorMismatch(
          quote: ReconciliationDebtQuote(items: debtors),
          payerRoles: roles,
          unitId: widget.unitId,
          matchId: matchId,
        );
        return Padding(
          padding: EdgeInsets.only(top: widget.topPadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.estimate != null && payable != null)
                widget.estimate!(payable),
              FlatDebtLines(
                debt: FlatDebt._(debtors: debtors),
                paying: sender?.payableDebt != null || showWarning
                    ? null
                    : widget.paying,
              ),
              if (sender?.payableDebt != null && payable != null)
                Text('Ödemeye uygun borç: ${formatTry(payable)}'),
              if (showWarning && sender != null && matchId != null) ...[
                const SizedBox(height: AppSpacing.xs),
                _SenderDebtorNotice(
                  senderRole: sender.role,
                  otherRole: (others.isEmpty ? debtors.first : others.first).debtorType,
                  movedTo: movedTo,
                  matchId: matchId,
                  actionIdPrefix: widget.actionIdPrefix,
                  onMove: widget.onMove,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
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
    this.earlier = const [],
  });

  /// Lines of the same batch that post before this one.
  final List<EarlierLine> earlier;
  final Future<ReconciliationDebtQuote?> quote;
  final String? unitId;
  final Decimal paying;
  final Widget Function(Decimal? owed) estimate;
  final String matchId;
  final Future<Map<String, ReconciliationPayer>> payerRoles;

  /// The debtor role the manager chose instead of the sender's.
  final String? movedTo;
  final ValueChanged<String?> onMove;

  @override
  State<ImportRowDebt> createState() => _ImportRowDebtState();
}

class _ImportRowDebtState extends State<ImportRowDebt> {
  // Combined once per pair of futures, so a rebuild (for example when the
  // manager toggles the move) does not restart the loading state.
  late Future<(ReconciliationDebtQuote?, Map<String, ReconciliationPayer>)> _future;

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

  Future<(ReconciliationDebtQuote?, Map<String, ReconciliationPayer>)> _load() async =>
      (await widget.quote, await widget.payerRoles);

  @override
  Widget build(BuildContext context) {
    final matchId = widget.matchId;
    final movedTo = widget.movedTo;
    final paying = widget.paying;
    final estimate = widget.estimate;
    final onMove = widget.onMove;
    return FutureBuilder<(ReconciliationDebtQuote?, Map<String, ReconciliationPayer>)>(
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
        final sender = roles[matchId];
        final serverDebtors = sender?.debtors;
        if ((data == null && serverDebtors == null) || id == null) {
          return estimate(null);
        }
        final debtors =
            serverDebtors ??
            debtorsAfter(data!.forUnit(id), widget.earlier, roles);
        // The same debtor rule as posting: a transfer settles only its
        // payer's role, so the estimate is made against that debt.
        final payable = reconciliationPayableDebt(
          sender,
          movedTo,
          debtors,
          afterEarlierLines: serverDebtors == null && widget.earlier.isNotEmpty,
        );
        final others = [
          for (final d in debtors)
            if (sender != null && d.debtorType != sender.role) d,
        ];
        final showWarning = hasSenderDebtorMismatch(
          quote: serverDebtors != null
              ? ReconciliationDebtQuote(items: debtors)
              : data,
          payerRoles: roles,
          unitId: id,
          matchId: matchId,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (payable != null)
              estimate(payable)
            else if (debtors.length <= 1)
              estimate(debtors.isEmpty ? Decimal.zero : debtors.single.total),
            if (debtors.isNotEmpty)
              FlatDebtLines(
                debt: FlatDebt._(debtors: debtors),
                paying: sender?.payableDebt != null || showWarning ? null : paying,
              ),
            if (sender?.payableDebt != null && payable != null)
              Text('Ödemeye uygun borç: ${formatTry(payable)}'),
            if (sender != null && showWarning)
              _SenderDebtorNotice(
                senderRole: sender.role,
                otherRole: (others.isEmpty ? debtors.first : others.first).debtorType,
                movedTo: movedTo,
                matchId: matchId,
                actionIdPrefix: 'import_apply_other_',
                onMove: onMove,
              ),
          ],
        );
      },
    );
  }
}
