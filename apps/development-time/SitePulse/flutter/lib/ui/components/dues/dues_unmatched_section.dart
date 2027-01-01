import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';

import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../dashboard/dashboard_controller.dart';
import '../../design_system/sp_feedback.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../features/reconciliation/widgets/reconciliation_debt_view.dart';
import '../../features/reconciliation/widgets/reconciliation_reject_flow.dart';

typedef UnmatchedAssignment =
    Future<bool> Function({
      required ReconciliationQueueItem item,
      required String block,
      required int unitNo,
      required bool rememberSenderIban,
      required Map<String, String> debtorAssignments,
    });

/// Bank transfers not yet matched to a unit. Both the flat chooser and its
/// confirmation open inline in the same card, so a row is assigned without
/// leaving the list (#2261 UX7-14) and remembers the sender IBAN only when the
/// manager leaves that option ticked.
class DuesUnmatchedSection extends StatefulWidget {
  final DashboardController controller;
  final List<ReconciliationQueueItem> unmatchedItems;

  /// Test seam for the posting call; defaults to the controller's reconciliation.
  final UnmatchedAssignment? assign;

  const DuesUnmatchedSection({
    super.key,
    required this.controller,
    required this.unmatchedItems,
    this.assign,
  });

  @override
  State<DuesUnmatchedSection> createState() => _DuesUnmatchedSectionState();
}

class _DuesUnmatchedSectionState extends State<DuesUnmatchedSection> {
  String? _expandedMatchId;
  String _query = '';
  String? _assigningId;
  String? _confirmingMatchId;
  FlatPaymentStatus? _confirmingFlat;
  bool _rememberIban = true;
  String? _debtorAssignment;
  Future<ReconciliationDebtQuote?>? _quote;
  Future<Map<String, ReconciliationPayer>>? _payerRoles;

  bool _matches(FlatPaymentStatus flat) {
    final query = foldTurkish(_query.trim());
    if (query.isEmpty) return true;
    return [
      flat.flatDesc,
      flat.ownerName,
      flat.residentName,
      ...flat.registeredPayerNames,
    ].any((value) => foldTurkish(value).contains(query));
  }

  void _chooseFlat(ReconciliationQueueItem item, FlatPaymentStatus flat) {
    setState(() {
      _confirmingMatchId = item.matchId;
      _confirmingFlat = flat;
      _debtorAssignment = null;
      _rememberIban = item.transaction.senderIban?.isNotEmpty ?? false;
      _quote = widget.controller.reconciliationController
          .debtQuote(item.transaction.date)
        ..ignore();
      _payerRoles = widget.controller.reconciliationController
          .payerRoles([
            item.copyWith(matchedUnitId: flat.id, assignedUnitId: flat.id),
          ])
          .catchError((_) => const <String, ReconciliationPayer>{});
    });
  }

  Future<void> _assign(
    ReconciliationQueueItem item,
    FlatPaymentStatus flat,
  ) async {
    if (_assigningId != null) return;
    setState(() => _assigningId = item.matchId);
    try {
      final assign = widget.assign;
      final ok = assign != null
          ? await assign(
              item: item,
              block: flat.block,
              unitNo: flat.unitNo,
              rememberSenderIban: _rememberIban,
              debtorAssignments: {item.matchId: ?_debtorAssignment},
            )
          : await widget.controller.assignAndConfirmTransaction(
              item: item,
              block: flat.block,
              unitNo: flat.unitNo,
              rememberSenderIban: _rememberIban,
              debtorAssignments: {item.matchId: ?_debtorAssignment},
            );
      if (!mounted) return;
      if (!ok) {
        SpToast.error(
          context,
          widget.controller.reconciliationController.confirmationError ??
              'Banka işlemi onaylanamadı.',
        );
        return;
      }
      final flatDesc = unitLabel(flat.block, flat.unitNo);
      final detail = widget.controller.reconciliationSuccessMessage;
      SpToast.success(
        context,
        detail != null
            ? '$flatDesc (${flat.residentLabel}) ile eşleştirildi. $detail'
            : '$flatDesc (${flat.residentLabel}) ile eşleştirildi ve onaylandı!',
      );
      setState(() {
        _expandedMatchId = null;
        _confirmingMatchId = null;
        _confirmingFlat = null;
        _query = '';
      });
    } catch (error) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _assigningId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark
                ? AppColors.lightTextPrimary
                : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(SpIcons.info, color: AppColors.accentCyan, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Aşağıdaki transferler banka ekstresinde mevcut fakat açıklamada daire veya sakin adı bulunamadığı için otomatik eşleştirilemedi. Listeden ilgili daireye dokunarak doğrudan atayabilirsiniz.',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (widget.unmatchedItems.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: const Center(
              child: Column(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    color: AppColors.accentGreen,
                    size: 36,
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Harika! Eşleşmeyen banka hareketi bulunmuyor.',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Eşleşme bekleyen transfer yok.',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              ),
            ),
          )
        else
          for (final item in widget.unmatchedItems)
            _buildUnmatchedItemCard(context, item),
      ],
    );
  }

  Widget _buildUnmatchedItemCard(
    BuildContext context,
    ReconciliationQueueItem item,
  ) {
    final isDark = AppColors.isDark(context);
    final expanded = _expandedMatchId == item.matchId;
    final flats = widget.controller.flatsList.where(_matches).toList();
    final busy = _assigningId == item.matchId;
    final confirming =
        _confirmingMatchId == item.matchId && _confirmingFlat != null;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.accentOrange.withValues(alpha: 0.5),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.accentOrange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Daire Belirlenemedi',
                  style: TextStyle(
                    color: AppColors.warningText(context),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  '${item.transaction.date.day.toString().padLeft(2, '0')}.${item.transaction.date.month.toString().padLeft(2, '0')}.${item.transaction.date.year}',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item.transaction.description,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Referans: ${item.transaction.transactionId}',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  formatTry(item.transaction.amount),
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: testId(
              'btn_assign_unmatched_${item.matchId}',
              ElevatedButton.icon(
                key: Key('btn_assign_unmatched_${item.matchId}'),
                onPressed: busy
                    ? null
                    : () => setState(() {
                        _expandedMatchId = expanded ? null : item.matchId;
                        _query = '';
                      }),
                icon: const Icon(Icons.add_home_work_outlined, size: 16),
                label: Text(
                  expanded ? 'Daire listesini kapat' : 'Daire Seç & Eşle',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.warningFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
              ),
            ),
          ),
          if (expanded) ...[
            const SizedBox(height: 10),
            testId(
              'unmatched_flat_search_${item.matchId}',
              TextField(
                key: Key('unmatched_flat_search_${item.matchId}'),
                onChanged: (value) => setState(() => _query = value),
                decoration: const InputDecoration(
                  labelText: 'Daire ara',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(height: 6),
            if (flats.isEmpty)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Aramaya uyan daire yok.'),
              )
            else
              Material(
                color: Colors.transparent,
                child: Column(
                  children: [
                    for (final flat in flats)
                      testId(
                        'assign_flat_${flat.id}',
                        ListTile(
                          key: Key(
                            'unmatched_flat_${item.matchId}_${flat.id}',
                          ),
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            Icons.home,
                            color: AppColors.accentCyan,
                          ),
                          title: Text(flat.flatDesc),
                          subtitle: Text(flat.residentLabel),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: busy ? null : () => _chooseFlat(item, flat),
                        ),
                      ),
                  ],
                ),
              ),
            if (confirming) _buildConfirmPanel(context, item),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: testId(
              'btn_reject_unmatched_${item.matchId}',
              TextButton.icon(
                onPressed: () => rejectStatementLine(
                  context,
                  item,
                  widget.controller.rejectReconciliationMatch,
                ),
                icon: const Icon(Icons.block, size: 15),
                label: const Text('Reddet'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.dangerText(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConfirmPanel(
    BuildContext context,
    ReconciliationQueueItem item,
  ) {
    final flat = _confirmingFlat!;
    final txn = item.transaction;
    final hasIban = txn.senderIban != null && txn.senderIban!.isNotEmpty;
    final busy = _assigningId == item.matchId;
    return testId(
      'unmatched_confirm_${item.matchId}',
      Container(
        key: Key('unmatched_confirm_${item.matchId}'),
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.accentGreen.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: AppColors.accentGreen.withValues(alpha: 0.35),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ödeme Eşleştirme Onayı',
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Daire: ${flat.flatDesc} · ${flat.residentLabel}',
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Gönderen: ${txn.senderName ?? 'Bilinmiyor'} · '
              'Tutar: ${formatTry(txn.amount)}',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
              ),
            ),
            MatchedDebtPanel(
              quote: _quote ?? Future.value(),
              unitId: flat.id,
              paying: txn.amount,
              listedFallback: flat.amountDue,
              topPadding: 6,
              matchId: item.matchId,
              payerRoles: _payerRoles,
              movedTo: _debtorAssignment,
              onMove: (role) => setState(() => _debtorAssignment = role),
              actionIdPrefix: 'manual_apply_other_',
              estimate: (owed) => Text(
                'Tahmini: ${describeReconciliationAllocation(item, owed: owed)}',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary(context),
                ),
              ),
            ),
            if (hasIban) ...[
              const SizedBox(height: 8),
              Material(
                type: MaterialType.transparency,
                child: testId(
                  'unmatched_remember_iban_${item.matchId}',
                  CheckboxListTile(
                  key: Key('unmatched_remember_iban_${item.matchId}'),
                  value: _rememberIban,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: busy
                      ? null
                      : (value) => setState(() {
                          _rememberIban = value ?? false;
                        }),
                  title: Text(
                    "Bu Gönderici IBAN'ını ${flat.flatDesc} ile Kalıcı Eşle",
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    'Gelecek ödemelerde bu hesaptan (${txn.senderIban}) '
                    'yapılan transferler ${flat.flatDesc} '
                    '(${flat.residentLabel}) ile otomatik eşleştirilir.',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              alignment: WrapAlignment.end,
              children: [
                testId(
                  'unmatched_confirm_cancel_${item.matchId}',
                  TextButton(
                    key: Key('unmatched_confirm_cancel_${item.matchId}'),
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            _confirmingMatchId = null;
                            _confirmingFlat = null;
                            _debtorAssignment = null;
                          }),
                    child: const Text('Vazgeç'),
                  ),
                ),
                testId(
                  'btn_confirm_assignment',
                  FilledButton.icon(
                    key: const Key('btn_confirm_assignment'),
                    onPressed: busy ? null : () => _assign(item, flat),
                    icon: const Icon(Icons.check, size: 16),
                    label: const Text('Eşleştirmeyi Onayla'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
