import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tonal_button.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../../l10n/app_strings.dart';
import '../../../components/sp_dialog_pages.dart';
import 'reconciliation_confirmation_sections.dart';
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
  int _previewSeq = 0;
  bool _previewLoading = false;
  bool _previewError = false;
  late final TextEditingController _messageController;
  late String _lastDefaultMessage;
  bool _sendMessage = false;
  bool _settlesOwnerCapitalDues = false;

  bool get _canConfirm =>
      _movedTo.isEmpty || (!_previewLoading && !_previewError);

  bool _hasMissingMovedRole(Map<String, ReconciliationPayer> roles) =>
      _movedTo.keys.any((matchId) => !roles.containsKey(matchId));

  Future<Map<String, ReconciliationPayer>> _trackRoles(
    Future<Map<String, ReconciliationPayer>> future,
  ) {
    final seq = ++_previewSeq;
    _previewLoading = true;
    _previewError = false;
    var isSync = true;
    final tracked = future.then(
      (roles) {
        if (!mounted || seq != _previewSeq) return _resolvedRoles;
        void apply() {
          _resolvedRoles = roles;
          _previewLoading = false;
          _previewError = _hasMissingMovedRole(roles);
          _syncDefaultMessage();
        }

        if (isSync) {
          apply();
        } else {
          setState(apply);
        }
        return roles;
      },
      onError: (_, _) {
        if (!mounted || seq != _previewSeq) return _resolvedRoles;
        void apply() {
          _previewLoading = false;
          _previewError = true;
        }

        if (isSync) {
          apply();
        } else {
          setState(apply);
        }
        return _resolvedRoles;
      },
    );
    isSync = false;
    return tracked;
  }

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

  void _retryPreview() {
    if (widget.reloadPayerRoles == null) return;
    setState(() {
      _refreshTrackedRoles();
    });
  }

  void _clearAssignments() {
    if (_movedTo.isEmpty) return;
    final removedIds = _movedTo.keys.toList(growable: false);
    setState(() {
      _movedTo.clear();
      _previewError = false;
      _refreshTrackedRoles();
    });
    _syncDefaultMessage();
    for (final matchId in removedIds) {
      widget.onDebtorAssignmentChanged?.call(matchId, null);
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
    if (!_canConfirm) return;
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
              ReconciliationConfirmationHeader(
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
                ReconciliationSingleItemCard(
                  item: single,
                  displayName: _singleDisplayName,
                  occupant: _singleNames?.occupant,
                  quote: _trackedQuoteFor(single.transaction.date),
                  payerRoles: _trackedPayerRoles,
                  movedTo: _movedTo[single.matchId],
                  onMove: (role) => _onMove(single.matchId, role),
                )
              else ...[
                ReconciliationBatchItemsSummary(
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
              if (_movedTo.isNotEmpty && _previewLoading) ...[
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        AppStrings.reconciliationPreviewLoading,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ] else if (_movedTo.isNotEmpty && _previewError) ...[
                const SizedBox(height: AppSpacing.md),
                SpGuidanceCard(
                  icon: Icons.warning_amber_rounded,
                  tone: SpTone.danger,
                  tonedBorder: true,
                  title: AppStrings.reconciliationPreviewFailedTitle,
                  message: AppStrings.reconciliationPreviewFailedMessage,
                  action: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    alignment: WrapAlignment.center,
                    children: [
                      if (widget.reloadPayerRoles != null)
                        SpTonalButton(
                          id: 'reconciliation_preview_retry',
                          label: AppStrings.retry,
                          icon: Icons.refresh,
                          tone: SpTone.info,
                          onPressed: _retryPreview,
                        ),
                      SpTonalButton(
                        id: 'reconciliation_preview_clear_assignment',
                        label: AppStrings.reconciliationPreviewClearAssignment,
                        icon: Icons.close,
                        tone: SpTone.warning,
                        onPressed: _clearAssignments,
                      ),
                    ],
                  ),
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
                      onPressed: _canConfirm ? _confirm : null,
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
