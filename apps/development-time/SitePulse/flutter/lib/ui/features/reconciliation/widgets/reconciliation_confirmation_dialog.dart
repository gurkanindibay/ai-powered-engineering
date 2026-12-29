import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../../l10n/app_strings.dart';
import '../../../components/sp_dialog_pages.dart';
import 'reconciliation_debt_view.dart';

/// Confirmation result returned by [showReconciliationConfirmationPage].
typedef ReconciliationConfirmationResult = ({
  bool settlesOwnerCapitalDues,
  String? optionalMessage,
  Map<String, String> debtorAssignments,
});

String _singleConfirmationRecipient({
  required ReconciliationQueueItem item,
  required ({String? payer, String? occupant}) names,
  required ReconciliationPayer? sender,
  required String? movedTo,
}) {
  final occupant = names.occupant;
  if (occupant == null) {
    return names.payer ?? item.matchedResidentName ?? 'Kat Sakini';
  }
  if (movedTo == null && sender?.hasPayableDebt == false) {
    return names.payer ?? occupant;
  }
  if (movedTo == 'TENANT') {
    return occupant;
  }
  if (movedTo == 'OWNER' || (movedTo == null && sender?.role == 'OWNER')) {
    return names.payer ?? occupant;
  }
  return occupant;
}

/// Controller-free confirmation page shared by single-item and batch
/// reconciliation approvals.
Future<ReconciliationConfirmationResult?> showReconciliationConfirmationPage({
  required BuildContext context,
  required List<ReconciliationQueueItem> items,
  required Future<ReconciliationDebtQuote?> Function(DateTime) quoteFor,
  required Future<Map<String, ReconciliationPayer>> payerRoles,
  Future<Map<String, ReconciliationPayer>> Function(
    List<ReconciliationQueueItem> items,
    Map<String, String> movedTo,
    bool settlesOwnerCapitalDues,
  )?
  reloadPayerRoles,
  Map<String, String> initialDebtorAssignments = const {},
  void Function(String matchId, String? role)? onDebtorAssignmentChanged,
  bool isBatch = false,
}) {
  assert(items.isNotEmpty);
  return showSpPage<ReconciliationConfirmationResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ReconciliationConfirmationBody(
      items: items,
      quoteFor: quoteFor,
      payerRoles: payerRoles,
      reloadPayerRoles: reloadPayerRoles,
      initialDebtorAssignments: initialDebtorAssignments,
      onDebtorAssignmentChanged: onDebtorAssignmentChanged,
      isBatch: isBatch,
    ),
  );
}

class _ReconciliationConfirmationBody extends StatefulWidget {
  const _ReconciliationConfirmationBody({
    required this.items,
    required this.quoteFor,
    required this.payerRoles,
    this.reloadPayerRoles,
    required this.initialDebtorAssignments,
    required this.onDebtorAssignmentChanged,
    required this.isBatch,
  });

  final List<ReconciliationQueueItem> items;
  final Future<ReconciliationDebtQuote?> Function(DateTime) quoteFor;
  final Future<Map<String, ReconciliationPayer>> payerRoles;
  final Future<Map<String, ReconciliationPayer>> Function(
    List<ReconciliationQueueItem> items,
    Map<String, String> movedTo,
    bool settlesOwnerCapitalDues,
  )?
  reloadPayerRoles;
  final Map<String, String> initialDebtorAssignments;
  final void Function(String matchId, String? role)? onDebtorAssignmentChanged;
  final bool isBatch;

  @override
  State<_ReconciliationConfirmationBody> createState() =>
      _ReconciliationConfirmationBodyState();
}

class _ReconciliationConfirmationBodyState
    extends State<_ReconciliationConfirmationBody> {
  late final ReconciliationQueueItem? _single;
  late final ({String? payer, String? occupant})? _singleNames;
  late final String _singleDisplayName;
  late final Decimal _totalAmount;
  late final Map<String, String> _movedTo;
  final Map<DateTime, Future<ReconciliationDebtQuote?>> _itemQuotes = {};
  final Map<DateTime, ReconciliationDebtQuote?> _resolvedQuotes = {};
  late Future<Map<String, ReconciliationPayer>> _trackedPayerRoles;
  Map<String, ReconciliationPayer> _resolvedRoles = const {};
  late final TextEditingController _messageController;
  late String _lastDefaultMessage;
  bool _sendMessage = false;
  bool _settlesOwnerCapitalDues = false;

  Future<Map<String, ReconciliationPayer>> _trackRoles(
    Future<Map<String, ReconciliationPayer>> future,
  ) =>
      future.then(
        (roles) {
          _resolvedRoles = roles;
          if (mounted) _syncDefaultMessage();
          return roles;
        },
        onError: (_, _) {
          _resolvedRoles = const {};
          return const <String, ReconciliationPayer>{};
        },
      );

  @override
  void initState() {
    super.initState();
    _single = widget.items.length == 1 && !widget.isBatch
        ? widget.items.first
        : null;
    _singleNames = _single == null ? null : reconciliationPayerNames(_single);
    _singleDisplayName = _singleNames?.payer ?? 'Kat Sakini';
    _totalAmount = widget.items.fold<Decimal>(
      Decimal.zero,
      (sum, item) => sum + item.transaction.amount,
    );
    _movedTo = Map<String, String>.from(widget.initialDebtorAssignments);

    _trackedPayerRoles = _trackRoles(widget.payerRoles);

    _lastDefaultMessage = _buildDefaultMessage(
      _single == null
          ? ''
          : _singleConfirmationRecipient(
              item: _single,
              names: _singleNames!,
              sender: null,
              movedTo: _movedTo[_single.matchId],
            ),
    );
    _messageController = TextEditingController(text: _lastDefaultMessage);
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<ReconciliationDebtQuote?> _trackedQuoteFor(DateTime date) =>
      _itemQuotes.putIfAbsent(date, () {
        final future = widget.quoteFor(date);
        return future.then<ReconciliationDebtQuote?>((q) {
          _resolvedQuotes[date] = q;
          return q;
        });
      });

  String _buildDefaultMessage(String recipient) => _single != null
      ? 'Sayın $recipient, ${_single.matchedUnitDesc} nolu bağımsız bölümünüze ait ${formatTry(_single.transaction.amount)} tutarındaki aidat ödemeniz onaylanmış ve kayıtlara işlenmiştir. Teşekkür ederiz.'
      : 'Sayın Kat Sakini, aidat ödemeniz banka ekstresi ile eşleştirilmiş ve tahsilatınız muhasebeleştirilmiştir. Teşekkür ederiz.';

  void _syncDefaultMessage() {
    if (_single == null) return;
    final recipient = _singleConfirmationRecipient(
      item: _single,
      names: _singleNames!,
      sender: _resolvedRoles[_single.matchId],
      movedTo: _movedTo[_single.matchId],
    );
    final nextDefault = _buildDefaultMessage(recipient);
    if (_messageController.text == _lastDefaultMessage) {
      _messageController.text = nextDefault;
    }
    _lastDefaultMessage = nextDefault;
  }

  void _refreshTrackedRoles() {
    if (widget.reloadPayerRoles case final reload?) {
      _trackedPayerRoles = _trackRoles(
        reload(
          widget.items,
          Map<String, String>.from(_movedTo),
          _settlesOwnerCapitalDues,
        ),
      );
    }
  }

  void _onMove(String matchId, String? role) {
    setState(() {
      if (role == null) {
        _movedTo.remove(matchId);
      } else {
        _movedTo[matchId] = role;
      }
      _refreshTrackedRoles();
    });
    _syncDefaultMessage();
    widget.onDebtorAssignmentChanged?.call(matchId, role);
  }

  void _confirm() {
    final assignments = <String, String>{
      for (final item in widget.items)
        if (hasSenderDebtorMismatch(
          quote: _resolvedRoles[item.matchId]?.debtors != null
              ? ReconciliationDebtQuote(
                  items: _resolvedRoles[item.matchId]!.debtors!,
                )
              : _resolvedQuotes[item.transaction.date],
          payerRoles: _resolvedRoles,
          unitId: item.matchedUnitId,
          matchId: item.matchId,
        ))
          item.matchId: ?_movedTo[item.matchId],
    };
    Navigator.pop<ReconciliationConfirmationResult>(context, (
      settlesOwnerCapitalDues: _settlesOwnerCapitalDues,
      optionalMessage: _sendMessage ? _messageController.text.trim() : null,
      debtorAssignments: assignments,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final single = _single;
    return SpDialogPage(
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ConfirmationHeader(
                icon: single != null
                    ? Icons.verified_user_outlined
                    : Icons.check_circle_outline,
                title: single != null
                    ? 'Ödeme Eşleştirme Onayı'
                    : 'Eşleştirme ve Tahsilat Onayı',
                subtitle: single != null
                    ? '${single.matchedUnitDesc} ($_singleDisplayName) için ödeme onayı'
                    : '${widget.items.length} daire için ödeme onayı ve opsiyonel bildirim',
              ),
              const SizedBox(height: 18),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _settlesOwnerCapitalDues,
                title: Text(
                  single != null
                      ? 'Malik adına demirbaş borcuna işle'
                      : 'Seçili ödemeleri malik demirbaş borcuna işle',
                ),
                subtitle: const Text(
                  'Açıklama tek başına bu işlemi seçmez.',
                ),
                onChanged: (value) => setState(() {
                  _settlesOwnerCapitalDues = value ?? false;
                  _refreshTrackedRoles();
                }),
              ),
              if (single != null)
                _SingleItemCard(
                  item: single,
                  displayName: _singleDisplayName,
                  occupant: _singleNames?.occupant,
                  quote: _trackedQuoteFor(single.transaction.date),
                  payerRoles: _trackedPayerRoles,
                  movedTo: _movedTo[single.matchId],
                  onMove: (role) => _onMove(single.matchId, role),
                )
              else ...[
                _BatchItemsSummary(
                  items: widget.items,
                  quoteFor: _trackedQuoteFor,
                  payerRoles: _trackedPayerRoles,
                  movedTo: _movedTo,
                  onMove: _onMove,
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'Toplam Onaylanacak:',
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                          fontSize: Theme.of(
                            context,
                          ).textTheme.bodySmall!.fontSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        formatTry(_totalAmount),
                        style: TextStyle(
                          color: AppColors.successText(context),
                          fontSize: Theme.of(
                            context,
                          ).textTheme.bodyLarge!.fontSize,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              Material(
                type: MaterialType.transparency,
                child: CheckboxListTile(
                  value: _sendMessage,
                  activeColor: AppColors.accentCyan,
                  onChanged: (val) =>
                      setState(() => _sendMessage = val ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    single != null
                        ? 'Sakine Bilgilendirme Mesajı Gönder (Opsiyonel)'
                        : 'Sakinlere Bilgilendirme Mesajı Gönder (Opsiyonel)',
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (_sendMessage) ...[
                const SizedBox(height: 6),
                TextFormField(
                  textInputAction: TextInputAction.newline,
                  controller: _messageController,
                  maxLines: 3,
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Mesaj metni',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    hintText: single != null
                        ? 'Sakine iletilecek mesaj metnini düzenleyebilirsiniz...'
                        : 'Ev sahiplerine iletilecek mesaj metnini düzenleyebilirsiniz...',
                    filled: true,
                    fillColor: isDark
                        ? AppColors.lightTextPrimary
                        : const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      borderSide: BorderSide(color: AppColors.border(context)),
                    ),
                    contentPadding: const EdgeInsets.all(AppSpacing.md),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.md,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppRadius.control,
                          ),
                        ),
                      ),
                      child: const Text(AppStrings.cancel),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _confirm,
                      icon: const Icon(Icons.check, size: 16),
                      label: Text(
                        single != null
                            ? 'Eşleştirmeyi Onayla'
                            : 'Onayla ve Kaydet',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.successFill,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.md,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppRadius.control,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConfirmationHeader extends StatelessWidget {
  const _ConfirmationHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.accentGreen.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          child: Icon(icon, color: AppColors.accentGreen, size: 24),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: Theme.of(context).textTheme.bodyLarge!.fontSize,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SingleItemCard extends StatelessWidget {
  const _SingleItemCard({
    required this.item,
    required this.displayName,
    required this.occupant,
    required this.quote,
    required this.payerRoles,
    required this.movedTo,
    required this.onMove,
  });

  final ReconciliationQueueItem item;
  final String displayName;
  final String? occupant;
  final Future<ReconciliationDebtQuote?> quote;
  final Future<Map<String, ReconciliationPayer>> payerRoles;
  final String? movedTo;
  final ValueChanged<String?> onMove;

  @override
  Widget build(BuildContext context) {
    final txn = item.transaction;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: [
                    const Icon(
                      Icons.apartment,
                      color: AppColors.accentCyan,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      item.matchedUnitDesc,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      ' • $displayName',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: Theme.of(
                          context,
                        ).textTheme.bodySmall!.fontSize,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: Text(
                  formatTry(txn.amount),
                  style: TextStyle(
                    color: AppColors.successText(context),
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          if (occupant != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Daire sakini: $occupant',
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                ),
              ),
            ),
          if (item.matchedUnitId case final unitId?)
            MatchedDebtPanel(
              quote: quote,
              unitId: unitId,
              paying: txn.amount,
              matchId: item.matchId,
              payerRoles: payerRoles,
              movedTo: movedTo,
              onMove: onMove,
              actionIdPrefix: 'confirm_apply_other_',
              estimate: (owed) => Text(
                'Tahmini: ${describeReconciliationAllocation(item, owed: owed)}',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            txn.description,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
            ),
          ),
        ],
      ),
    );
  }
}

class _BatchItemsSummary extends StatelessWidget {
  const _BatchItemsSummary({
    required this.items,
    required this.quoteFor,
    required this.payerRoles,
    required this.movedTo,
    required this.onMove,
  });

  final List<ReconciliationQueueItem> items;
  final Future<ReconciliationDebtQuote?> Function(DateTime) quoteFor;
  final Future<Map<String, ReconciliationPayer>> payerRoles;
  final Map<String, String> movedTo;
  final void Function(String matchId, String? role) onMove;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: AppColors.border(context)),
      ),
      // Every match stays visible: the dialog body scrolls, not this list.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: List.generate(items.length, (i) {
          final item = items[i];
          final names = reconciliationPayerNames(item);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (i > 0) Divider(color: AppColors.border(context), height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 4,
                      children: [
                        const Icon(
                          Icons.apartment,
                          size: 14,
                          color: AppColors.accentCyan,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          item.matchedUnitDesc,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: Theme.of(
                              context,
                            ).textTheme.bodySmall!.fontSize,
                          ),
                        ),
                        if (names.payer != null)
                          Text(
                            ' • ${names.payer}',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: Theme.of(
                                context,
                              ).textTheme.bodySmall!.fontSize,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: Text(
                      formatTry(item.transaction.amount),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: Theme.of(
                          context,
                        ).textTheme.bodySmall!.fontSize,
                        color: AppColors.successText(context),
                      ),
                    ),
                  ),
                ],
              ),
              if (names.occupant != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Daire sakini: ${names.occupant}',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
                    ),
                  ),
                ),
              if (item.matchedUnitId case final unitId?)
                MatchedDebtPanel(
                  quote: quoteFor(item.transaction.date),
                  earlier: earlierLines(items, item, movedTo),
                  unitId: unitId,
                  paying: item.transaction.amount,
                  matchId: item.matchId,
                  payerRoles: payerRoles,
                  movedTo: movedTo[item.matchId],
                  onMove: (role) => onMove(item.matchId, role),
                  actionIdPrefix: 'confirm_apply_other_',
                  estimate: (owed) => Text(
                    'Tahmini: ${describeReconciliationAllocation(item, owed: owed)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                ),
            ],
          );
        }),
      ),
    );
  }
}
