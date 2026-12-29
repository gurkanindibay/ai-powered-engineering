import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import '../../../dashboard/dashboard_controller.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../../../components/app_fullscreen_page.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import '../widgets/reconciliation_account_section.dart';
import '../widgets/reconciliation_approval_flows.dart';
import '../widgets/reconciliation_batch_debt.dart';
import '../widgets/reconciliation_queue_item_card.dart';
import '../widgets/reconciliation_report_section.dart';
import '../widgets/statement_upload_section.dart';

class BankStatementReconciliationPage extends StatefulWidget {
  final DashboardController controller;
  final Future<ReconciliationDebtQuote?> Function(DateTime)? loadDebtQuote;
  final Future<Map<String, ReconciliationPayer>> Function(List<ReconciliationQueueItem>)?
  loadPayerRoles;

  const BankStatementReconciliationPage({
    super.key,
    required this.controller,
    this.loadDebtQuote,
    this.loadPayerRoles,
  });

  static Future<void> open(
    BuildContext context, {
    required DashboardController controller,
  }) {
    return AppFullscreenPage.push(
      context: context,
      builder: (_) => BankStatementReconciliationPage(controller: controller),
    );
  }

  @override
  State<BankStatementReconciliationPage> createState() => _BankStatementReconciliationPageState();
}

class _BankStatementReconciliationPageState extends State<BankStatementReconciliationPage> {
  final TextEditingController _textController = TextEditingController();
  final Set<String> _selectedMatchIds = {};
  final Map<String, String> _movedTo = {};
  String _filterStatus = 'ALL'; // 'ALL', 'MATCHED', 'UNMATCHED', 'GIDER'

  /// One quote per value date in the queue.
  final Map<DateTime, Future<ReconciliationDebtQuote?>> _quotes = {};
  final Map<String, String> _pendingRowKeys = {};
  String _payerRolesKey = '';
  Future<Map<String, ReconciliationPayer>> _payerRolesFuture = Future.value(const {});

  Future<ReconciliationDebtQuote?> _quoteFor(DateTime date) =>
      _quotes.putIfAbsent(
        date,
        () => (widget.loadDebtQuote ??
                widget.controller.reconciliationController.debtQuote)(date)
          ..ignore(),
      );

  Future<Map<String, ReconciliationPayer>> _payerRolesFor(
    List<ReconciliationQueueItem> queue,
  ) {
    final pending = queue
        .where((q) => q.isPendingApproval && q.hasUnit)
        .toList(growable: false);
    final nextRowKeys = <String, String>{
      for (final q in pending)
        q.matchId: '${q.assignedUnitId ?? q.matchedUnitId}:${q.transaction.senderName ?? ''}:${q.transaction.date}',
    };
    _movedTo.removeWhere(
      (matchId, _) => nextRowKeys[matchId] != _pendingRowKeys[matchId],
    );
    // A posted or newly parsed line changes what the flats owe (#2081).
    if (!mapEquals(nextRowKeys, _pendingRowKeys)) _quotes.clear();
    _pendingRowKeys
      ..clear()
      ..addAll(nextRowKeys);

    if (pending.isEmpty) {
      _payerRolesKey = '';
      return _payerRolesFuture = Future.value(const {});
    }
    final useControllerBatch = widget.loadPayerRoles == null;
    final key = pending
        .map(
          (q) => useControllerBatch
              ? '${q.matchId}:${q.assignedUnitId ?? q.matchedUnitId}:${q.transaction.senderName ?? ''}:${q.transaction.date}:${_selectedMatchIds.contains(q.matchId)}:${_movedTo[q.matchId] ?? ''}'
              : '${q.matchId}:${q.assignedUnitId ?? q.matchedUnitId}:${q.transaction.senderName ?? ''}:${q.transaction.date}',
        )
        .join('|');
    if (key != _payerRolesKey) {
      _payerRolesKey = key;
      _payerRolesFuture = (useControllerBatch
              ? widget.controller.reconciliationController.payerRoles(
                  pending,
                  selectedMatchIds: Set<String>.from(_selectedMatchIds),
                  debtorAssignments: Map<String, String>.from(_movedTo),
                )
              : widget.loadPayerRoles!(pending))
          .catchError((_, _) => const <String, ReconciliationPayer>{})
        ..ignore();
      _payerRolesFuture.then((roles) {
        if (!mounted) return;
        for (final item in pending) {
          final role = roles[item.matchId];
          final moved = _movedTo[item.matchId];
          if (moved != null &&
              (role == null || (moved == role.role && role.hasPayableDebt))) {
            setState(() => _movedTo.remove(item.matchId));
          }
        }
      });
    }
    return _payerRolesFuture;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await widget.controller.fetchReconciliationQueue();
      await widget.controller.fetchBankAccount();
      if (mounted) {
        setState(() {
          _selectAllPending();
        });
      }
    });
  }

  void _selectAllPending() {
    _selectedMatchIds.clear();
    for (final item in widget.controller.reconciliationQueue) {
      if (item.isApprovable) {
        _selectedMatchIds.add(item.matchId);
      }
    }
  }

  @override
  void dispose() {
    // Clear any stale format rejection banner when leaving the statement page
    // without calling notifyListeners() during widget tree disposal.
    widget.controller.reconciliationController.bankStatementError = null;
    _textController.dispose();
    super.dispose();
  }



  // The page is its own route, so it has to follow the controller itself.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final queue = widget.controller.reconciliationQueue;
    final payerRolesFuture = _payerRolesFor(queue);

    final selectedTotal = queue
        .where((q) => _selectedMatchIds.contains(q.matchId) && q.isApprovable)
        .fold<Decimal>(Decimal.zero, (sum, item) => sum + item.transaction.amount);

    final unmatchedItems = queue.where((q) => q.isUnmatched).toList();
    final expenseItems = queue.where((q) => q.status == 'GIDER').toList();
    final alreadyUploadedItems = queue.where((q) => q.isAlreadyUploaded).toList();

    List<ReconciliationQueueItem> displayedQueue = queue;
    if (_filterStatus == 'MATCHED') {
      displayedQueue = queue.where((q) => q.isApprovable || q.status == 'ONAYLANDI').toList();
    } else if (_filterStatus == 'ALREADY_UPLOADED') {
      displayedQueue = alreadyUploadedItems;
    } else if (_filterStatus == 'UNMATCHED') {
      displayedQueue = unmatchedItems;
    } else if (_filterStatus == 'GIDER') {
      displayedQueue = expenseItems;
    } else if (_filterStatus == 'REJECTED') {
      displayedQueue = queue.where((q) => q.isRejected).toList();
    }

    return AppFullscreenPage(
      title: 'Banka Ekstresi & Eşleştirme',
      subtitle: 'Excel, CSV veya SWIFT MT940 formatında yükleyin',
      icon: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.accentCyan.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(Icons.account_balance, color: AppColors.accentCyan, size: 20),
      ),
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          ElevatedButton.icon(
            onPressed: _selectedMatchIds.isEmpty
                ? null
                : () => showBatchConfirmationDialog(
                      context,
                      widget.controller,
                      _selectedMatchIds,
                      setState,
                      quoteFor: _quoteFor,
                      payerRoles: payerRolesFuture,
                      initialDebtorAssignments: _movedTo,
                      onDebtorAssignmentChanged: (matchId, role) => setState(() {
                        if (role == null) {
                          _movedTo.remove(matchId);
                        } else {
                          _movedTo[matchId] = role;
                        }
                      }),
                    ),
            icon: const Icon(Icons.check_circle_outline, size: 18),
            label: Text(
              _selectedMatchIds.isEmpty
                  ? 'Seçili İşlem Yok'
                  : 'Seçilenleri Onayla & Aidatları Düş (${formatTry(selectedTotal)})',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.successFill,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ReconciliationAccountSection(controller: widget.controller),
          StatementUploadSection(
            controller: widget.controller,
            textController: _textController,
            selectedMatchIds: _selectedMatchIds,
            update: setState,
            onSelectAllPending: _selectAllPending,
          ),
          ReconciliationReportSection(
            queue: queue,
            filterStatus: _filterStatus,
            onFilterChanged: (filter) => setState(() => _filterStatus = filter),
          ),

          // 5. Reconciliation Queue Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 4, children: [
                  Text(
                    _filterStatus == 'MATCHED'
                        ? 'Eşleşen İşlemler'
                        : (_filterStatus == 'ALREADY_UPLOADED'
                            ? 'Daha Önce Yüklenen / Ödenen İşlemler'
                            : (_filterStatus == 'UNMATCHED'
                                ? 'Eşleşmeyen İşlemler'
                                : (_filterStatus == 'GIDER'
                                    ? 'Gider / Masraf İşlemleri'
                                    : (_filterStatus == 'REJECTED'
                                        ? 'Reddedilen İşlemler'
                                        : 'Tüm Hareketler')))),
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
                    decoration: BoxDecoration(
                      color: displayedQueue.isNotEmpty ? AppColors.accentCyan : AppColors.border(context),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${displayedQueue.length}',
                      style: TextStyle(color: Colors.white, fontSize: Theme.of(context).textTheme.bodySmall!.fontSize, fontWeight: FontWeight.bold),
                    ),
                  ),
                ])),
              if (displayedQueue.isNotEmpty)
                TextButton(
                  onPressed: () {
                    setState(() {
                      final pendingIds = displayedQueue.where((q) => q.isApprovable).map((q) => q.matchId).toSet();
                      if (_selectedMatchIds.containsAll(pendingIds) && pendingIds.isNotEmpty) {
                        _selectedMatchIds.removeAll(pendingIds);
                      } else {
                        _selectedMatchIds.addAll(pendingIds);
                      }
                    });
                  },
                  child: Text(
                    _selectedMatchIds.isNotEmpty ? 'Seçimi Düzenle' : 'Tümünü Seç',
                    style: TextStyle(fontSize: Theme.of(context).textTheme.bodySmall!.fontSize, color: AppColors.primaryText(context)),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 8),

          // 6. Results List
          if (displayedQueue.isEmpty)
            Container(
              padding: const EdgeInsets.all(AppSpacing.xl),
              decoration: BoxDecoration(
                color: AppColors.surface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Center(
                child: Text(
                  queue.isEmpty
                      ? 'Henüz bekleyen veya işlenmiş banka hareketi bulunmuyor. Ekstre metnini alana yapıştırabilir veya dosya yükleyebilirsiniz.'
                      : 'Seçili filtreye uygun işlem bulunmuyor.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary(context), fontSize: 13),
                ),
              ),
            )
          else
            ...displayedQueue.map(
              (item) => ReconciliationQueueItemCard(
                controller: widget.controller,
                item: item,
                earlier: item.isApprovable
                    ? earlierLines(
                        queue,
                        item,
                        _movedTo,
                        include: (line) =>
                            line.isApprovable &&
                            _selectedMatchIds.contains(line.matchId),
                      )
                    : const [],
                quote: _quoteFor(item.transaction.date),
                payerRoles: payerRolesFuture,
                movedTo: _movedTo[item.matchId],
                onMoveDebtor: (role) => setState(() {
                  if (role == null) {
                    _movedTo.remove(item.matchId);
                  } else {
                    _movedTo[item.matchId] = role;
                  }
                }),
                selectedMatchIds: _selectedMatchIds,
                update: setState,
              ),
            ),

          const SizedBox(height: 40),
        ],
      ),
    );
  }



}
