import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/skipped_bank_line.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../testing/test_id.dart';
import '../../design_system/sp_feedback.dart';
import '../../features/reconciliation/widgets/reconciliation_debt_view.dart';
import '../sp_dialog_pages.dart';
import 'skipped_statement_lines.dart';

/// Client-side estimate of how a matched transfer will be applied to [owed],
/// the debt on its value date, or else the listed `outstandingBalance`
/// (server-side allocation is authoritative when the payment is posted).
String describeImportAllocation(ReconciliationQueueItem item, {Decimal? owed}) =>
    describeReconciliationAllocation(item, owed: owed);

/// Shows the statement import summary with a selectable breakdown of every
/// matched transfer before bulk approval posts any payment.
class ImportSummaryReviewDialog extends StatefulWidget {
  final List<ReconciliationQueueItem> queue;
  final String fileName;
  final List<SkippedBankLine> skippedLines;
  final int statementLineCount;
  final int alreadyWaitingCount;
  final Future<bool> Function(
    List<String> matchIds,
    Map<String, String> debtorAssignments,
  )
  onConfirm;

  /// Whose debt posting each line settles, by match id.
  final Future<Map<String, ReconciliationPayer>> Function(List<ReconciliationQueueItem>)?
  loadPayerRoles;

  /// Batch-aware payer-role preview taking active selection and overrides.
  final Future<Map<String, ReconciliationPayer>> Function(
    List<ReconciliationQueueItem> items, {
    Set<String>? selectedMatchIds,
    Map<String, String> debtorAssignments,
  })?
  loadBatchPayerRoles;
  final VoidCallback onShowUnmatched;
  final VoidCallback? onOpenDetail;

  /// Why [onConfirm] last returned false.
  final String? Function()? failureReason;

  /// Authoritative confirmation message from [onConfirm], when available.
  final String? Function()? successMessage;

  /// Debt on a transfer's value date, late fee included.
  final Future<ReconciliationDebtQuote?> Function(DateTime)? loadDebtQuote;

  const ImportSummaryReviewDialog({
    super.key,
    required this.queue,
    required this.fileName,
    this.skippedLines = const [],
    this.statementLineCount = 0,
    this.alreadyWaitingCount = 0,
    required this.onConfirm,
    required this.onShowUnmatched,
    this.onOpenDetail,
    this.failureReason,
    this.successMessage,
    this.loadDebtQuote,
    this.loadPayerRoles,
    this.loadBatchPayerRoles,
  });

  @override
  State<ImportSummaryReviewDialog> createState() =>
      _ImportSummaryReviewDialogState();
}

class _ImportSummaryReviewDialogState extends State<ImportSummaryReviewDialog> {
  late final List<ReconciliationQueueItem> _matchedItems;
  late final List<ReconciliationQueueItem> _unmatchedItems;
  late final List<ReconciliationQueueItem> _alreadyUploadedItems;
  late final List<ReconciliationQueueItem> _expenseItems;
  late final Set<String> _selectedIds;
  late Future<Map<String, ReconciliationPayer>> _payerRoles;

  /// Match id to the debtor role the manager moved the line to.
  final Map<String, String> _movedTo = {};

  /// One quote per value date in the statement.
  final Map<DateTime, Future<ReconciliationDebtQuote?>> _quotes = {};

  Future<ReconciliationDebtQuote?> _quoteFor(DateTime date) =>
      _quotes.putIfAbsent(
        date,
        () =>
            (widget.loadDebtQuote?.call(date) ?? Future.value())..ignore(),
      );

  Future<Map<String, ReconciliationPayer>> _fetchPayerRoles() {
    if (widget.loadBatchPayerRoles case final batchLoader?) {
      return batchLoader(
        _matchedItems,
        selectedMatchIds: Set<String>.from(_selectedIds),
        debtorAssignments: Map<String, String>.from(_movedTo),
      )..ignore();
    }
    return (widget.loadPayerRoles?.call(_matchedItems) ?? Future.value(const {}))
      ..ignore();
  }

  @override
  void initState() {
    super.initState();
    final queue = widget.queue;
    _matchedItems = queue.where((q) => q.isApprovable).toList();
    _unmatchedItems = queue.where((q) => q.isUnmatched).toList();
    _alreadyUploadedItems = queue.where((q) => q.isAlreadyUploaded).toList();
    _expenseItems = queue.where((q) => q.status == 'GIDER').toList();
    _selectedIds = _matchedItems.map((m) => m.matchId).toSet();
    _payerRoles = _fetchPayerRoles();
  }

  static String _valueDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

  Decimal _sum(Iterable<ReconciliationQueueItem> items) {
    var total = Decimal.zero;
    for (final item in items) {
      total += item.transaction.amount;
    }
    return total;
  }

  String _flatLabel(ReconciliationQueueItem item) {
    final block = item.matchedBlock;
    final unitNo = item.matchedUnitNumber;
    if (block != null && block.isNotEmpty && unitNo != null && unitNo > 0) {
      return unitLabel(block, unitNo);
    }
    if (unitNo != null && unitNo > 0) return 'D:$unitNo';
    return 'Daire eşleşmesi';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final selectedMatched =
        _matchedItems.where((m) => _selectedIds.contains(m.matchId)).toList();
    final selectedSum = _sum(selectedMatched);
    final unmatchedSum = _sum(_unmatchedItems);
    final alreadyUploadedSum = _sum(_alreadyUploadedItems);
    final expenseSum = _sum(_expenseItems);

    return SpDialogPage(
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            // The rows' borders and ink are painted on the nearest Material:
            // this one keeps them inside the scroll area, above the actions.
            child: Material(
              type: MaterialType.transparency,
              clipBehavior: Clip.hardEdge,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: SpTone.info.tint(context),
                            borderRadius: BorderRadius.circular(AppRadius.control),
                          ),
                          child: Icon(
                            Icons.analytics_outlined,
                            color: SpTone.info.accent(context),
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'İçe Aktarma Ara Sonucu',
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                widget.fileName,
                                style: TextStyle(
                                  color: AppColors.textSecondary(context),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _SummaryTile(
                      id: 'import_summary_matched',
                      tone: SpTone.success,
                      icon: Icons.check_circle,
                      label: selectedMatched.length == _matchedItems.length
                          ? 'Eşleşen Daireler (${_matchedItems.length})'
                          : 'Eşleşen Daireler (${selectedMatched.length}/${_matchedItems.length})',
                      amountText: formatTry(selectedSum),
                    ),
                    if (_matchedItems.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _matchedItems.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppSpacing.xs),
                          itemBuilder: (context, index) {
                            final item = _matchedItems[index];
                            final checked = _selectedIds.contains(item.matchId);
                            final sender = item.transaction.senderName?.trim();
                            final resident = item.matchedResidentName?.trim();
                            final payerText = (sender != null && sender.isNotEmpty)
                                ? sender
                                : (resident != null && resident.isNotEmpty
                                      ? resident
                                      : 'Bilinmeyen gönderici');
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                testId(
                                  'import_matched_row_${item.matchId}',
                                  CheckboxListTile(
                                    key: Key(
                                      'import_matched_row_${item.matchId}',
                                    ),
                                    dense: true,
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.sm,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.chip,
                                      ),
                                      side: BorderSide(
                                        color: AppColors.border(context),
                                      ),
                                    ),
                                    value: checked,
                                    onChanged: (value) {
                                      setState(() {
                                        if (value == true) {
                                          _selectedIds.add(item.matchId);
                                        } else {
                                          _selectedIds.remove(item.matchId);
                                        }
                                        if (widget.loadBatchPayerRoles != null) {
                                          _payerRoles = _fetchPayerRoles();
                                        }
                                      });
                                    },
                                    title: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${_flatLabel(item)} · $payerText',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.textPrimary(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.sm),
                                        Text(
                                          formatTry(item.transaction.amount),
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                            color: AppColors.textPrimary(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Valör: ${_valueDate(item.transaction.date)}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: AppColors.textSecondary(
                                              context,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.sm,
                                  ),
                                  child: ImportRowDebt(
                                    quote: _quoteFor(item.transaction.date),
                                    unitId: item.matchedUnitId,
                                    earlier: earlierLines(
                                      _matchedItems,
                                      item,
                                      _movedTo,
                                      include: (line) =>
                                          _selectedIds.contains(line.matchId),
                                    ),
                                    paying: item.transaction.amount,
                                    matchId: item.matchId,
                                    payerRoles: _payerRoles,
                                    movedTo: _movedTo[item.matchId],
                                    onMove: (role) => setState(() {
                                      if (role == null) {
                                        _movedTo.remove(item.matchId);
                                      } else {
                                        _movedTo[item.matchId] = role;
                                      }
                                      if (widget.loadBatchPayerRoles != null) {
                                        _payerRoles = _fetchPayerRoles();
                                      }
                                    }),
                                    estimate: (owed) => Text(
                                      'Tahmini: ${describeImportAllocation(item, owed: owed)}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary(context),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    _SummaryTile(
                      id: 'import_summary_unmatched',
                      tone: SpTone.warning,
                      icon: Icons.help_outline,
                      label: 'Eşleşemeyen (${_unmatchedItems.length})',
                      amountText: formatTry(unmatchedSum),
                    ),
                    if (_alreadyUploadedItems.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      _SummaryTile(
                        id: 'import_summary_already_uploaded',
                        tone: SpTone.info,
                        icon: Icons.history,
                        label:
                            'Mükerrer / Zaten Yüklendi (${_alreadyUploadedItems.length})',
                        amountText: formatTry(alreadyUploadedSum),
                      ),
                    ],
                    if (_expenseItems.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      _SummaryTile(
                        id: 'import_summary_expense',
                        tone: SpTone.neutral,
                        icon: Icons.receipt_long,
                        label: 'Gider / Masraf (${_expenseItems.length})',
                        subtitle: 'Tahsilata dahil edilmedi',
                        amountText: formatTry(expenseSum),
                      ),
                    ],
                    SkippedStatementLines(
                      skipped: widget.skippedLines,
                      lineCount: widget.statementLineCount,
                      alreadyWaiting: widget.alreadyWaitingCount,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, AppSpacing.sm, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_matchedItems.isNotEmpty)
                  SizedBox(
                    width: double.infinity,
                    child: testId(
                      'btn_confirm_matched_import',
                      ElevatedButton.icon(
                        key: const Key('btn_confirm_matched_import'),
                        onPressed: selectedMatched.isEmpty
                            ? null
                            : () async {
                                final ids =
                                    selectedMatched.map((m) => m.matchId).toList();
                                final messenger = ScaffoldMessenger.of(context);
                                Navigator.pop(context);
                                final ok = await widget.onConfirm(ids, {
                                  for (final id in ids)
                                    if (_movedTo[id] case final role?) id: role,
                                });
                                if (ok) {
                                  SpToast.showOn(
                                    messenger,
                                    widget.successMessage?.call() ??
                                        '${ids.length} dairenin aidat tahsilatı onaylandı!',
                                    ToastKind.success,
                                  );
                                } else {
                                  SpToast.showOn(
                                    messenger,
                                    widget.failureReason?.call() ??
                                        'Aidat tahsilatı onaylanamadı. Lütfen tekrar deneyin.',
                                    ToastKind.error,
                                  );
                                }
                              },
                        icon: const Icon(Icons.done_all, size: 16),
                        label: Text(
                          'Seçili Eşleşenleri Onayla & Kaydet (${selectedMatched.length})',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.successFill,
                          foregroundColor: AppColors.onFill,
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.md,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.control),
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    if (_unmatchedItems.isNotEmpty)
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onShowUnmatched();
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: SpTone.warning.accent(context),
                            side: BorderSide(color: SpTone.warning.accent(context)),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.control),
                            ),
                          ),
                          child: const Text(
                            'Eşleşmeyenleri Gör',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    if (_unmatchedItems.isNotEmpty)
                      const SizedBox(width: AppSpacing.sm),
                    if (widget.onOpenDetail != null)
                      Expanded(
                        child: TextButton(
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onOpenDetail!();
                          },
                          child: Text(
                            'Tam Ekran Detay',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.primaryText(context),
                            ),
                          ),
                        ),
                      ),
              ],
            ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryTile extends StatelessWidget {
  final String? id;
  final SpTone tone;
  final IconData icon;
  final String label;
  final String? subtitle;
  final String amountText;

  const _SummaryTile({
    this.id,
    required this.tone,
    required this.icon,
    required this.label,
    this.subtitle,
    required this.amountText,
  });

  @override
  Widget build(BuildContext context) {
    final child = Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tone.tint(context),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(
          color: tone.accent(context).withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(icon, color: tone.accent(context), size: 18),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: tone.accent(context),
                          fontSize: 13,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            amountText,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: tone.accent(context),
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
    return id == null ? child : testId(id!, child);
  }
}
