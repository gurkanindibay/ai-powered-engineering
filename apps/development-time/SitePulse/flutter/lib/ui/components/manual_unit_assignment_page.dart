import '../../testing/test_id.dart';
import 'package:flutter/material.dart';
import '../../l10n/app_strings.dart';
import '../features/reconciliation/widgets/reconciliation_debt_view.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';
import 'package:sitepulse_domain/domain/text/block_code.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'app_fullscreen_page.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'sp_dialog_pages.dart';
class ManualUnitAssignmentPage extends StatefulWidget {
  final List<FlatPaymentStatus> flats;
  final ReconciliationQueueItem item;

  /// Debt on the transfer's value date, late fee included.
  final Future<ReconciliationDebtQuote?> Function(DateTime)? loadDebtQuote;

  /// Whose debt posting each line settles, by match id.
  final Future<Map<String, String>> Function(List<ReconciliationQueueItem>)?
  loadPayerRoles;

  const ManualUnitAssignmentPage({
    super.key,
    required this.flats,
    required this.item,
    this.loadDebtQuote,
    this.loadPayerRoles,
  });

  @override
  State<ManualUnitAssignmentPage> createState() => _ManualUnitAssignmentPageState();
}

class _ManualUnitAssignmentPageState extends State<ManualUnitAssignmentPage> {
  static final _ibanSeparators = RegExp(r'[\s\-_]');
  static final _unitNumberHint = RegExp(r'\b(?:daire|d|no)\s+(\d+)\b');
  static final _blockHint = RegExp(r'\b([a-z0-9]+)\s+blok\b');

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  late final Future<ReconciliationDebtQuote?> _quote =
      (widget.loadDebtQuote?.call(widget.item.transaction.date) ??
            Future.value())
        ..ignore();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final txn = widget.item.transaction;

    String searchable(String text) => foldSearchText(text);
    final query = searchable(_searchQuery);
    final hint = '${txn.senderName ?? ''} ${txn.description}';
    final matchingNames = <String>{};
    final suggested = <String>{};
    var suggestedByNumber = false;
    String compactIban(String value) =>
        value.replaceAll(_ibanSeparators, '').toUpperCase();
    final ibanMatches = [
      for (final flat in widget.flats)
        if (flat.virtualIban != null &&
            compactIban(flat.virtualIban!).length >= 16 &&
            compactIban('${txn.description} ${txn.senderName ?? ''}')
                .contains(compactIban(flat.virtualIban!)))
          flat.id,
    ];
    for (final flat in widget.flats) {
      for (final name in [
        flat.ownerName,
        flat.residentName,
        ...flat.registeredPayerNames,
      ]) {
        if (containsFoldedName(hint, name)) {
          matchingNames.add(flat.id);
        }
      }
    }
    // Prefer the unit's virtual IBAN. A shared payer name needs a unique
    // matching flat number, and conflicting numbers remain unsuggested.
    if (ibanMatches.isNotEmpty) {
      if (ibanMatches.length == 1) suggested.add(ibanMatches.single);
    } else {
      final number = _unitNumberHint.firstMatch(searchable(hint))?.group(1);
      final block = _blockHint.firstMatch(searchable(hint))?.group(1);
      final eligible = [
        for (final flat in widget.flats)
          if ((number == null || flat.unitNo.toString() == number) &&
              (block == null || isSameBlockLabel(flat.block, block)))
            flat,
      ];
      final names = eligible.where((flat) => matchingNames.contains(flat.id)).toList();
      if (names.length == 1) {
        suggested.add(names.single.id);
      } else if (names.isEmpty && number != null && eligible.length == 1) {
        suggested.add(eligible.single.id);
        suggestedByNumber = true;
      }
    }
    final filteredFlats = widget.flats.where((flat) {
      if (query.isEmpty) return true;
      return [
        flat.flatDesc,
        flat.ownerName,
        flat.residentName,
        ...flat.registeredPayerNames,
      ].any((value) => searchable(value).contains(query));
    }).toList();
    final orderedFlats = [
      ...filteredFlats.where((flat) => suggested.contains(flat.id)),
      ...filteredFlats.where((flat) => !suggested.contains(flat.id)),
    ];
    return AppFullscreenPage(
      title: 'Manuel Daire Eşleştirme',
      subtitle: 'Banka işlemini atanacak daire ile eşleştirin',
      icon: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.accentCyan.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(Icons.apartment, color: AppColors.accentCyan, size: 20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Transaction Detail Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: Text(
                      'İşlem Tutarı',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    )),
                    Flexible(child: Text(
                      formatTry(txn.amount),
                      style: TextStyle(
                        color: AppColors.successText(context),
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    )),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  txn.description,
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (txn.senderName != null) ...[
                  const SizedBox(height: 4),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Icon(Icons.person_outline, size: 14, color: AppColors.accentCyan),
                      const SizedBox(width: 4),
                      Text(
                        'Gönderen: ${txn.senderName}',
                        style: TextStyle(
                          color: AppColors.primaryText(context),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 18),

          // 2. Search Field
          Container(
            decoration: BoxDecoration(
              color: isDark ? AppColors.lightTextPrimary : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border(context)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextFormField(
              textInputAction: TextInputAction.search,
              controller: _searchController,
              onChanged: (val) {
                setState(() {
                  _searchQuery = val.trim();
                });
              },
              decoration: InputDecoration(
                labelText: 'Daire ara',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                icon: const Icon(Icons.search, size: 18, color: AppColors.accentCyan),
                border: InputBorder.none,
                hintText: 'Daire no, blok veya sakin adı ile filtreleyin...',
                hintStyle: TextStyle(color: AppColors.textSecondary(context), fontSize: 13),
              ),
            ),
          ),

          const SizedBox(height: 16),

          // 3. Section Title
          Text(
            'Site Sakinleri & Bağımsız Bölümler (${filteredFlats.length})',
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),

          const SizedBox(height: 10),

          // 4. Flats List
          if (orderedFlats.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.surface(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Center(
                child: Text(
                  'Arama kriterine uygun daire bulunamadı.',
                  style: TextStyle(color: AppColors.textSecondary(context), fontSize: 13),
                ),
              ),
            )
          else
            ...orderedFlats.map((flat) => FlatDebtBuilder(
              quote: _quote,
              flat: flat,
              builder: (context, debt) {
              final isExactAmount = debt.matches(txn.amount);
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isExactAmount ? AppColors.accentGreen : AppColors.border(context),
                    width: isExactAmount ? 1.5 : 1.0,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  child: testId('assign_flat_${flat.id}', ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isExactAmount
                            ? AppColors.accentGreen.withValues(alpha: 0.15)
                            : AppColors.accentCyan.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.home,
                        color: isExactAmount ? AppColors.accentGreen : AppColors.accentCyan,
                        size: 20,
                      ),
                    ),
                    title: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          flat.flatDesc,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        if (suggested.contains(flat.id))
                          Text(
                            ibanMatches.isNotEmpty
                                ? 'Sanal IBAN ile eşleşiyor'
                                : suggestedByNumber
                                      ? 'Daire numarasıyla eşleşiyor'
                                      : 'Gönderen adıyla eşleşiyor',
                            style: TextStyle(
                              color: AppColors.successText(context),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (flat.ownerName.trim().isNotEmpty)
                          Text('Kat maliki: ${flat.ownerName}'),
                        if (flat.residentName.trim().isNotEmpty &&
                            searchable(flat.residentName) !=
                                searchable(flat.ownerName))
                          Text('Sakin: ${flat.residentName}'),
                        if (!flat.hasResident &&
                            flat.ownerName.trim().isEmpty)
                          Text(flat.residentLabel),
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FlatDebtLines(debt: debt),
                              if (isExactAmount) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.accentGreen
                                        .withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(
                                      6,
                                    ),
                                  ),
                                  child: Text(
                                    '%100 Tutar Eşleşmesi',
                                    style: TextStyle(
                                      color: AppColors.successText(
                                        context,
                                      ),
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.accentCyan),
                    onTap: () => _confirmAssignment(flat),
                  )),
                ),
              );
            })),

          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Future<void> _confirmAssignment(FlatPaymentStatus flat) async {
    final txn = widget.item.transaction;
    bool sendMessage = false;
    bool rememberIban = txn.senderIban != null && txn.senderIban!.isNotEmpty;
    String? movedTo;
    final payerRolesFuture =
        (widget.loadPayerRoles?.call([
                  widget.item.copyWith(matchedUnitId: flat.id),
                ]) ??
                Future.value(const <String, String>{}))
            .catchError((_, _) => const <String, String>{})
          ..ignore();
    final messageController = TextEditingController(
      text:
          'Sayın ${flat.hasResident ? flat.residentName : "Kat Sakini"}, ${flat.flatDesc} nolu dairenize ait ${formatTry(txn.amount)} tutarındaki aidat ödemeniz banka hareketleri ile eşleştirilmiş ve onaylanmıştır. Teşekkür ederiz.',
    );

    final confirmed = await showSpPage<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            final isDark = AppColors.isDark(dialogCtx);
            return SpDialogPage(
              backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 520),
                padding: const EdgeInsets.all(24),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.accentCyan.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.verified_user_outlined, color: AppColors.accentCyan, size: 24),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Ödeme Eşleştirme Onayı',
                                  style: TextStyle(
                                    color: AppColors.textPrimary(dialogCtx),
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Ödemeyi daire ile eşleştirip onaylayın',
                                  style: TextStyle(
                                    color: AppColors.textSecondary(dialogCtx),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // Host / Unit Info Card
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surface(dialogCtx),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border(dialogCtx)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.apartment, color: AppColors.accentCyan, size: 16),
                                const SizedBox(width: 6),
                                Text(
                                  'Daire: ${flat.flatDesc}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Kat Maliki / Sakin: ${flat.residentLabel}',
                              style: TextStyle(color: AppColors.textPrimary(dialogCtx), fontSize: 12),
                            ),
                            MatchedDebtPanel(
                              quote: _quote,
                              unitId: flat.id,
                              paying: txn.amount,
                              listedFallback: flat.amountDue,
                              topPadding: 4,
                              matchId: widget.item.matchId,
                              payerRoles: payerRolesFuture,
                              movedTo: movedTo,
                              onMove: (role) =>
                                  setDialogState(() => movedTo = role),
                              actionIdPrefix: 'manual_apply_other_',
                              estimate: (owed) => Text(
                                'Tahmini: ${describeReconciliationAllocation(widget.item, owed: owed)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary(dialogCtx),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Payment Info Card
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.accentGreen.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.accentGreen.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Eşleştirilecek Ödeme Tutarı',
                                    style: TextStyle(fontSize: 12, color: AppColors.successText(context), fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    formatTry(txn.amount),
                                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.successText(context)),
                                  ),
                                  if (txn.senderName != null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Gönderen: ${txn.senderName}',
                                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary(dialogCtx)),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const Icon(Icons.link, color: AppColors.accentGreen, size: 28),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Remember Sender IBAN Option for Site Manager
                      if (txn.senderIban != null && txn.senderIban!.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: rememberIban
                                ? AppColors.accentCyan.withValues(alpha: 0.08)
                                : AppColors.surface(dialogCtx),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: rememberIban
                                  ? AppColors.accentCyan.withValues(alpha: 0.35)
                                  : AppColors.border(dialogCtx),
                            ),
                          ),
                          child: Material(
                            type: MaterialType.transparency,
                            child: CheckboxListTile(
                              value: rememberIban,
                              activeColor: AppColors.accentCyan,
                              onChanged: (val) {
                                setDialogState(() {
                                  rememberIban = val ?? true;
                                });
                              },
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: Text(
                                'Bu Gönderici IBAN\'ını ${flat.flatDesc} ile Kalıcı Eşle',
                                style: TextStyle(
                                  color: AppColors.textPrimary(dialogCtx),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                'Gelecek ödemelerde bu hesaptan (${txn.senderIban}) yapılan transferler açıklama boş olsa dahi otomatik olarak ${flat.flatDesc} (${flat.residentLabel}) ile eşleştirilecektir.',
                                style: TextStyle(
                                  color: AppColors.textSecondary(dialogCtx),
                                  fontSize: 12,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      // Optional Message Request Section
                      Material(
                        type: MaterialType.transparency,
                        child: CheckboxListTile(
                          value: sendMessage,
                          activeColor: AppColors.accentCyan,
                          onChanged: (val) {
                            setDialogState(() {
                              sendMessage = val ?? false;
                            });
                          },
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(
                            'Sakine Bilgilendirme Mesajı Gönder (Opsiyonel)',
                            style: TextStyle(
                              color: AppColors.textPrimary(dialogCtx),
                              fontSize: 12,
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
                          style: TextStyle(color: AppColors.textPrimary(dialogCtx), fontSize: 12),
                          decoration: InputDecoration(
                            labelText: 'Mesaj metni',
                            floatingLabelBehavior: FloatingLabelBehavior.always,
                            hintText: 'Sakine iletilecek mesaj metnini düzenleyebilirsiniz...',
                            filled: true,
                            fillColor: isDark ? AppColors.lightTextPrimary : const Color(0xFFF8FAFC),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: AppColors.border(dialogCtx)),
                            ),
                            contentPadding: const EdgeInsets.all(12),
                          ),
                        ),
                      ],

                      const SizedBox(height: 22),

                      // Actions
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(dialogCtx, false),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              child: const Text(AppStrings.cancel),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: testId('btn_confirm_assignment', ElevatedButton.icon(
                              onPressed: () => Navigator.pop(dialogCtx, true),
                              icon: const Icon(Icons.check, size: 16),
                              label: const Text('Eşleştirmeyi Onayla'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.successFill,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                            )),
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

    if (confirmed == true && mounted) {
      Navigator.pop(
        context,
        ManualAssignmentResult(
          flat: flat,
          sendOptionalMessage: sendMessage,
          optionalMessageText: sendMessage ? messageController.text.trim() : null,
          rememberSenderIban: rememberIban,
          debtorAssignment: movedTo,
        ),
      );
    }
  }
}
