part of 'payment_tracking_page.dart';

class PaymentTrackingActions {
  static Future<void> openRecordManualPayment(
    BuildContext context, {
    required DashboardController controller,
    String? initialUnitId,
    VoidCallback? onSaved,
  }) async {
    await controller.fetchHomeOwners(siteId: controller.currentManagedSite?.id);
    if (!context.mounted) return;
    final units = controller.homeOwners;
    if (units.isEmpty) return;
    final amountCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String unitId = units.any((unit) => unit.unitId == initialUnitId)
        ? initialUnitId!
        : units.first.unitId;
    String role = 'TENANT';
    String channel = 'MANUAL_CASH';
    bool settlesOwnerCapitalDues = false;

    await AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AppFullscreenPage(
            title: 'Manuel Tahsilat Girişi',
            subtitle: 'Elden Nakit veya Havale Tahsilatı Kaydet',
            bottomBar: AppFullscreenPage.buildBottomBar(
              context: ctx,
              children: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    backgroundColor: AppColors.primaryFill,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    final amountError = validateMoneyInput(amountCtrl.text);
                    final amt = MoneyInput.parse(amountCtrl.text).amount;
                    if (amountError != null || amt == null) {
                      SpToast.error(
                        ctx,
                        amountError ?? MoneyInputMessages.invalid,
                      );
                      return;
                    }

                    final receipt = await controller.recordManualPayment(
                      unitId: unitId,
                      amount: amt,
                      payerName: nameCtrl.text.trim().isEmpty
                          ? 'Daire Sakini'
                          : nameCtrl.text.trim(),
                      payerRole: role,
                      paymentChannel: channel,
                      description: descCtrl.text.trim().isEmpty
                          ? null
                          : descCtrl.text.trim(),
                      settlesOwnerCapitalDues: settlesOwnerCapitalDues,
                    );

                    if (ctx.mounted) Navigator.pop(ctx);
                    if (receipt != null && context.mounted) {
                      onSaved?.call();
                      PaymentTrackingReceiptActions.openReceiptViewer(
                        context,
                        controller: controller,
                        identifier: receipt.receiptNumber,
                      );
                    }
                  },
                  child: const Text('Tahsilatı Kaydet & Makbuz Üret'),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Daire Seçimi',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  testId(
                    'payment_manual_unit',
                    DropdownButtonFormField<String>(
                      key: const Key('payment_manual_unit'),
                      value: unitId,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                      ),
                      items: units
                          .map(
                            (unit) => DropdownMenuItem(
                              value: unit.unitId,
                              child: testId(
                                'payment_manual_unit_option_${unit.unitNo}',
                                Text(
                                  '${unit.block}${unit.block.toUpperCase().contains('BLOK') ? '' : ' Blok'} D:${unit.unitNo}',
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setDialogState(() => unitId = value ?? unitId),
                    ),
                  ),
                  const SizedBox(height: 16),
                  testId(
                    'payment_manual_amount',
                    SpMoneyFormField(
                      controller: amountCtrl,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      restrictInput: true,
                      decoration: const InputDecoration(
                        labelText: 'Tahsil Edilen Tutar (₺)',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        prefixText: '₺ ',
                        hintText: '1400,00',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  testId(
                    'payment_manual_payer_name',
                    TextFormField(
                      textInputAction: TextInputAction.next,
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Ödeyen Kişi Adı',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        hintText: 'Örn: Kerem Yılmaz',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Ödeyen Rolü',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            testId(
                              'payment_manual_role',
                              DropdownButtonFormField<String>(
                                key: const Key('payment_manual_role'),
                                value: role,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                ),
                                items: [
                                  DropdownMenuItem(
                                    value: 'TENANT',
                                    child: testId(
                                      'payment_manual_role_option_tenant',
                                      const Text('Kiracı'),
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'OWNER',
                                    child: testId(
                                      'payment_manual_role_option_owner',
                                      const Text('Kat Maliki'),
                                    ),
                                  ),
                                ],
                                onChanged: (v) =>
                                    setDialogState(() => role = v ?? 'TENANT'),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Kanal',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              value: channel,
                              decoration: const InputDecoration(
                                border: OutlineInputBorder(),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'MANUAL_CASH',
                                  child: Text('Elden Nakit'),
                                ),
                                DropdownMenuItem(
                                  value: 'BANK_STATEMENT',
                                  child: Text('Banka Havalesi'),
                                ),
                              ],
                              onChanged: (v) => setDialogState(
                                () => channel = v ?? 'MANUAL_CASH',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    textInputAction: TextInputAction.done,
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Açıklama / Dekont Notu',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText: 'Örn: Asansör ve Demirbaş Harcaması Payı',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (role == 'TENANT')
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: settlesOwnerCapitalDues,
                      title: const Text('Malik adına demirbaş borcuna işle'),
                      subtitle: const Text(
                        'Açıklama tek başına bu işlemi seçmez.',
                      ),
                      onChanged: (value) => setDialogState(
                        () => settlesOwnerCapitalDues = value ?? false,
                      ),
                    ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: [
                      ActionChip(
                        label: const Text(
                          'Eylül Aidatı',
                          style: TextStyle(fontSize: 12),
                        ),
                        onPressed: () => setDialogState(
                          () => descCtrl.text = 'Eylül 2026 Aidat Ödemesi',
                        ),
                      ),
                      ActionChip(
                        label: const Text(
                          'Demirbaş - Asansör',
                          style: TextStyle(fontSize: 12),
                        ),
                        onPressed: () => setDialogState(
                          () => descCtrl.text =
                              'Demirbaş - Asansör Revizyon Payı',
                        ),
                      ),
                      ActionChip(
                        label: const Text(
                          'Çatı Onarımı',
                          style: TextStyle(fontSize: 12),
                        ),
                        onPressed: () => setDialogState(
                          () => descCtrl.text = 'Çatı Onarım Demirbaş Katkısı',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  static Future<void> openInterLedgerTransfer(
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
    final amountCtrl = TextEditingController(text: '1400.00');
    final noteCtrl = TextEditingController(
      text: 'Ev sahibi onaylı avanstan demirbaşa virman',
    );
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
                    onPressed: () async {
                      final amountError = validateMoneyInput(amountCtrl.text);
                      final amt = MoneyInput.parse(amountCtrl.text).amount;
                      if (amountError != null || amt == null) {
                        // Previously an invalid amount was ignored silently.
                        SpToast.error(
                          ctx,
                          amountError ?? MoneyInputMessages.invalid,
                        );
                        return;
                      }

                      final selected = unitId;
                      if (selected == null) return;
                      final res = await controller.executeInterLedgerTransfer(
                        unitId: selected,
                        amount: amt,
                        note: noteCtrl.text.trim(),
                      );

                      if (ctx.mounted) Navigator.pop(ctx);
                      if (res != null && context.mounted) {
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
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.indigo.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.indigo.withValues(alpha: 0.3),
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(SpIcons.info, color: Colors.indigo, size: 20),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Kat malikinin fazla yatırdığı veya kiracıdan kalan avans bakiyesi, doğrudan dairenin ortak demirbaş/yatırım borçlarına mahsup edilir.',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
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
                                '${u.block} Blok D:${u.unitNo} (Mevcut Avans: ${formatTry(u.advanceBalance)})',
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
                  TextFormField(
                    textInputAction: TextInputAction.done,
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
