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

/// Controller-free confirmation page shared by single-item and batch
/// reconciliation approvals.
Future<ReconciliationConfirmationResult?> showReconciliationConfirmationPage({
  required BuildContext context,
  required List<ReconciliationQueueItem> items,
  required Future<ReconciliationDebtQuote?> Function(DateTime) quoteFor,
  required Future<Map<String, String>> payerRoles,
  Map<String, String> initialDebtorAssignments = const {},
  void Function(String matchId, String? role)? onDebtorAssignmentChanged,
  bool isBatch = false,
}) async {
  assert(items.isNotEmpty);
  final single = items.length == 1 && !isBatch ? items.first : null;
  final singleNames = single == null ? null : reconciliationPayerNames(single);
  final singleDisplayName = singleNames?.payer ?? 'Kat Sakini';
  final totalAmount = items.fold<Decimal>(
    Decimal.zero,
    (sum, item) => sum + item.transaction.amount,
  );
  final movedTo = Map<String, String>.from(initialDebtorAssignments);

  bool sendMessage = false;
  bool settlesOwnerCapitalDues = false;
  final messageController = TextEditingController(
    text: single != null
        ? 'Sayın $singleDisplayName, ${single.matchedUnitDesc} nolu bağımsız bölümünüze ait ${formatTry(single.transaction.amount)} tutarındaki aidat ödemeniz onaylanmış ve kayıtlara işlenmiştir. Teşekkür ederiz.'
        : 'Sayın Kat Sakini, aidat ödemeniz banka ekstresi ile eşleştirilmiş ve tahsilatınız muhasebeleştirilmiştir. Teşekkür ederiz.',
  );

  final confirmed = await showSpPage<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          final isDark = AppColors.isDark(dialogCtx);
          return SpDialogPage(
            backgroundColor: isDark
                ? AppColors.darkSurface
                : AppColors.lightSurface,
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
                          ? '${single.matchedUnitDesc} ($singleDisplayName) için ödeme onayı'
                          : '${items.length} daire için ödeme onayı ve opsiyonel bildirim',
                    ),
                    const SizedBox(height: 18),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: settlesOwnerCapitalDues,
                      title: Text(
                        single != null
                            ? 'Malik adına demirbaş borcuna işle'
                            : 'Seçili ödemeleri malik demirbaş borcuna işle',
                      ),
                      subtitle: const Text(
                        'Açıklama tek başına bu işlemi seçmez.',
                      ),
                      onChanged: (value) => setDialogState(
                        () => settlesOwnerCapitalDues = value ?? false,
                      ),
                    ),
                    if (single != null)
                      _SingleItemCard(
                        item: single,
                        displayName: singleDisplayName,
                        occupant: singleNames?.occupant,
                        quote: quoteFor(single.transaction.date),
                        payerRoles: payerRoles,
                        movedTo: movedTo[single.matchId],
                        onMove: (role) {
                          setDialogState(() {
                            if (role == null) {
                              movedTo.remove(single.matchId);
                            } else {
                              movedTo[single.matchId] = role;
                            }
                          });
                          onDebtorAssignmentChanged?.call(single.matchId, role);
                        },
                      )
                    else ...[
                      _BatchItemsSummary(
                        items: items,
                        quoteFor: quoteFor,
                        payerRoles: payerRoles,
                        movedTo: movedTo,
                        onMove: (matchId, role) {
                          setDialogState(() {
                            if (role == null) {
                              movedTo.remove(matchId);
                            } else {
                              movedTo[matchId] = role;
                            }
                          });
                          onDebtorAssignmentChanged?.call(matchId, role);
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              'Toplam Onaylanacak:',
                              style: TextStyle(
                                color: AppColors.textSecondary(dialogCtx),
                                fontSize: Theme.of(
                                  context,
                                ).textTheme.bodySmall!.fontSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Flexible(
                            child: Text(
                              formatTry(totalAmount),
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
                        value: sendMessage,
                        activeColor: AppColors.accentCyan,
                        onChanged: (val) =>
                            setDialogState(() => sendMessage = val ?? false),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          single != null
                              ? 'Sakine Bilgilendirme Mesajı Gönder (Opsiyonel)'
                              : 'Sakinlere Bilgilendirme Mesajı Gönder (Opsiyonel)',
                          style: TextStyle(
                            color: AppColors.textPrimary(dialogCtx),
                            fontSize: Theme.of(
                              context,
                            ).textTheme.bodySmall!.fontSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    if (sendMessage) ...[
                      const SizedBox(height: 6),
                      TextFormField(
                        textInputAction: TextInputAction.newline,
                        controller: messageController,
                        maxLines: 3,
                        style: TextStyle(
                          color: AppColors.textPrimary(dialogCtx),
                          fontSize: Theme.of(
                            context,
                          ).textTheme.bodySmall!.fontSize,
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
                            borderRadius: BorderRadius.circular(
                              AppRadius.control,
                            ),
                            borderSide: BorderSide(
                              color: AppColors.border(dialogCtx),
                            ),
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
                            onPressed: () => Navigator.pop(dialogCtx, false),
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
                            onPressed: () => Navigator.pop(dialogCtx, true),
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
        },
      );
    },
  );

  if (confirmed != true) return null;
  final assignments = <String, String>{
    for (final item in items) item.matchId: ?movedTo[item.matchId],
  };
  return (
    settlesOwnerCapitalDues: settlesOwnerCapitalDues,
    optionalMessage: sendMessage ? messageController.text.trim() : null,
    debtorAssignments: assignments,
  );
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
  final Future<Map<String, String>> payerRoles;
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
  final Future<Map<String, String>> payerRoles;
  final Map<String, String> movedTo;
  final void Function(String matchId, String? role) onMove;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxHeight: 300),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        itemCount: items.length,
        separatorBuilder: (_, _) =>
            Divider(color: AppColors.border(context), height: 12),
        itemBuilder: (context, i) {
          final item = items[i];
          final names = reconciliationPayerNames(item);
          return Column(
            mainAxisSize: MainAxisSize.min,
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
        },
      ),
    );
  }
}
