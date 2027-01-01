part of 'payment_tracking_page.dart';

Future<void> openInterLedgerTransferFlow(
  BuildContext context, {
  required DashboardController controller,
  String? initialUnitId,
  VoidCallback? onCompleted,
}) async {
  // The site's real units and advance balances (STORY-10-04), never fixed sample units.
  // Refreshed on every open so the advance balances are current.
  await controller.fetchHomeOwners(siteId: controller.currentManagedSite?.id);
  if (!context.mounted) return;
  final units = controller.homeOwners;
  // Empty on purpose: the manager states the amount and the reason (#1823).
  final amountCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  String? transferError;
  bool sending = false;
  String? unitId = units.any((u) => u.unitId == initialUnitId)
      ? initialUnitId
      : (units.where((u) => u.advanceBalance > Decimal.zero).firstOrNull ??
                units.firstOrNull)
            ?.unitId;

  await AppFullscreenPage.push<Object?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        return AppFullscreenPage(
          title: 'Avansı Demirbaşa Aktar (Virman)',
          subtitle: 'Birikmiş Avans Bakiyesini Demirbaş Borcuna Mahsup Et',
          bottomBar: AppFullscreenPage.buildBottomBar(
            context: ctx,
            children: [
              testId(
                'btn_confirm_virman',
                ElevatedButton(
                  key: const Key('btn_confirm_virman'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    backgroundColor: Colors.indigo,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: sending
                      ? null
                      : () async {
                          final amountError = validateMoneyInput(
                            amountCtrl.text,
                          );
                          final amt = MoneyInput.parse(amountCtrl.text).amount;
                          if (amountError != null || amt == null) {
                            // Previously an invalid amount was ignored silently.
                            SpToast.error(
                              ctx,
                              amountError ?? MoneyInputMessages.invalid,
                            );
                            return;
                          }

                          final unit = units
                              .where((u) => u.unitId == unitId)
                              .firstOrNull;
                          if (unit == null) return;
                          if (amt > unit.advanceBalance) {
                            setDialogState(
                              () => transferError =
                                  'Tutar dairenin avans bakiyesini aşamaz (${formatTry(unit.advanceBalance)}).',
                            );
                            return;
                          }
                          final confirmed = await showSpConfirmDialog(
                            ctx,
                            title: 'Virmanı onaylıyor musunuz?',
                            message:
                                '${unitLabel(unit.block, unit.unitNo)} avansından ${formatTry(amt)} demirbaş borcuna aktarılacak.',
                            confirmLabel: 'Aktar',
                          );
                          if (!confirmed || !ctx.mounted) return;
                          setDialogState(() {
                            transferError = null;
                            sending = true;
                          });
                          final note = noteCtrl.text.trim();
                          final res = await controller
                              .executeInterLedgerTransfer(
                                unitId: unit.unitId,
                                amount: amt,
                                note: note.isEmpty ? null : note,
                              );

                          if (!ctx.mounted) return;
                          if (res == null) {
                            setDialogState(() {
                              sending = false;
                              transferError =
                                  controller
                                      .paymentsController
                                      .interLedgerError ??
                                  'Virman yapılamadı.';
                            });
                            return;
                          }
                          Navigator.pop(ctx);
                          if (context.mounted) {
                            SpToast.success(
                              context,
                              res['message']?.toString() ?? 'Virman başarılı',
                            );
                            onCompleted?.call();
                            final rcp = res['receipt_number']?.toString();
                            if (rcp != null) {
                              PaymentTrackingReceiptActions.openReceiptViewer(
                                context,
                                controller: controller,
                                identifier: rcp,
                              );
                            }
                          }
                        },
                  child: const Text('Virman İşlemini Onayla'),
                ),
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildVirmanNoticeBanner(),
                const SizedBox(height: 16),
                testId(
                  'virman_unit_dropdown',
                  DropdownButtonFormField<String>(
                    initialValue: unitId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Daire',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      border: const OutlineInputBorder(),
                      hintText: units.isEmpty
                          ? 'Sitede daire bulunamadı'
                          : null,
                    ),
                    items: [
                      for (final u in units)
                        DropdownMenuItem(
                          value: u.unitId,
                          child: testId(
                            'virman_unit_item_${u.unitId}',
                            Text(
                              '${unitLabel(u.block, u.unitNo)} (Mevcut Avans: ${formatTry(u.advanceBalance)})',
                              key: Key('virman_unit_item_${u.unitId}'),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                    ],
                    onChanged: (v) =>
                        setDialogState(() => unitId = v ?? unitId),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Virman Yapılacak Tutar (₺)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                testId(
                  'virman_amount_input',
                  SpMoneyFormField(
                    key: const Key('virman_amount_input'),
                    controller: amountCtrl,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    restrictInput: true,
                    decoration: const InputDecoration(
                      prefixText: '₺ ',
                      hintText: '0,00',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Açıklama / Mutabakat Notu',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                testId(
                  'virman_note_input',
                  TextFormField(
                    key: const Key('virman_note_input'),
                    textInputAction: TextInputAction.done,
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      hintText: 'İsteğe bağlı açıklama',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                if (transferError != null) ...[
                  const SizedBox(height: 12),
                  testId(
                    'virman_error',
                    Text(
                      transferError!,
                      key: const Key('virman_error'),
                      style: TextStyle(color: AppColors.dangerText(ctx)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}
