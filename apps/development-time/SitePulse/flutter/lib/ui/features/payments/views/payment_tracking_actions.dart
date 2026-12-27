part of 'payment_tracking_page.dart';

class PaymentTrackingActions {
  static Future<void> openRecordManualPayment(
    BuildContext context, {
    required DashboardController controller,
    String? initialUnitId,
    String? initialRole,
    Decimal? initialAmount,
    String? targetPeriod,
    List<FlatPaymentStatus> periodFlats = const [],
    String? targetExpenseType,
    String? targetProjectTitle,
    VoidCallback? onSaved,
  }) async {
    final siteId = controller.currentManagedSite?.id;
    final targeted = targetPeriod != null;
    if (!targeted) await controller.fetchHomeOwners(siteId: siteId);
    if (!context.mounted) return;
    final eligibleFlats = periodFlats.where(
      (flat) => flat.collectableDueIds.isNotEmpty,
    );
    final unitNumbers = <String, int>{
      if (targeted)
        for (final flat in eligibleFlats) flat.id: flat.unitNo
      else
        for (final unit in controller.homeOwners) unit.unitId: unit.unitNo,
    };
    final units = <String, String>{
      if (targeted)
        for (final flat in eligibleFlats) flat.id: flat.flatDesc
      else
        for (final unit in controller.homeOwners)
          unit.unitId:
              unitLabel(unit.block, unit.unitNo),
    };
    if (units.isEmpty ||
        (targeted &&
            initialUnitId != null &&
            !units.containsKey(initialUnitId))) {
      if (targeted) {
        SpToast.error(context, 'Bu dönemde tahsil edilecek borç bulunamadı.');
      }
      return;
    }

    final amountCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final flatsById = {for (final flat in eligibleFlats) flat.id: flat};
    String unitId = units.containsKey(initialUnitId)
        ? initialUnitId!
        : units.keys.first;
    String? role;
    String channel = 'MANUAL_CASH';
    bool settlesOwnerCapitalDues = false;
    bool saving = false;
    final occupancy = await controller.fetchOccupancyState(unitId);
    if (!context.mounted) return;
    final siteToday = occupancy?.today;
    if (siteToday == null) {
      SpToast.error(context, 'Sunucu tarihi alınamadı. Lütfen tekrar deneyin.');
      return;
    }
    DateTime paymentDate = siteToday;
    bool offerAlternative = false;

    // The general form has no per-role debts, so the occupancy decides.
    final tenantUnitIds = {
      if (!targeted)
        for (final unit in controller.homeOwners)
          if (unit.isTenantOccupied) unit.unitId,
    };
    bool offersTenant() =>
        tenantUnitIds.contains(unitId) || initialRole == 'TENANT';

    // The amount this form filled in itself; a typed amount is never replaced.
    var prefill = '';
    var autoAmount = '';

    void selectDebtor() {
      final flat = flatsById[unitId];
      final roles = flat?.collectableDueIds.keys.toList() ?? const [];
      role = targeted
          ? (roles.length == 1 ? roles.single : null)
          : targetExpenseType == 'CAPITAL_DUES'
          ? (initialRole ?? 'OWNER')
          : (tenantUnitIds.contains(unitId) ? 'TENANT' : 'OWNER');
      if (flat != null) {
        amountCtrl.text = role == null
            ? ''
            : flat.amountDue.toStringAsFixed(2).replaceAll('.', ',');
        prefill = autoAmount = amountCtrl.text;
      }
    }

    selectDebtor();
    if (!targeted) {
      role = initialRole ?? role;
      if (initialAmount != null) {
        amountCtrl.text = initialAmount.toStringAsFixed(2).replaceAll('.', ',');
        prefill = autoAmount = amountCtrl.text;
      }
    }

    // Blank is filled by the server with the flat's owner or tenant.
    String payerName() => nameCtrl.text.trim();

    /// The `payment_date` sent to the server; null books on today.
    DateTime? bookedOn() {
      final now = siteToday;
      final isToday =
          paymentDate.year == now.year &&
          paymentDate.month == now.month &&
          paymentDate.day == now.day;
      return offerAlternative || isToday
          ? null
          : DateTime(paymentDate.year, paymentDate.month, paymentDate.day, 12);
    }

    final route = MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AppFullscreenPage(
            title: 'Manuel Tahsilat Girişi',
            subtitle: targeted
                ? '$targetPeriod · ${units[unitId]}'
                : targetExpenseType == 'CAPITAL_DUES'
                ? '${targetProjectTitle != null ? '$targetProjectTitle · ' : ''}Demirbaş tahsilatı · ${units[unitId]}'
                : 'Genel tahsilat · Açık borçlara, varsa kalan tutar avansa',
            bottomBar: AppFullscreenPage.buildBottomBar(
              context: ctx,
              children: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    backgroundColor: AppColors.primaryFill,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: saving || role == null
                      ? null
                      : () async {
                          final amountError = validateMoneyInput(
                            amountCtrl.text,
                          );
                          final amt = MoneyInput.parse(amountCtrl.text).amount;
                          if (amountError != null || amt == null) {
                            SpToast.error(
                              ctx,
                              amountError ?? MoneyInputMessages.invalid,
                            );
                            return;
                          }

                          setDialogState(() => saving = true);
                          PaymentReceiptDto? receipt;
                          try {
                            receipt = await controller.paymentsController
                                .recordManualPayment(
                                  unitId: unitId,
                                  amount: amt,
                                  payerName: payerName(),
                                  payerRole: role!,
                                  siteId: siteId,
                                  targetPeriod: targetPeriod,
                                  targetDueIds:
                                      flatsById[unitId]
                                          ?.collectableDueIds[role] ??
                                      const [],
                                  targetExpenseType: targetExpenseType,
                                  paymentChannel: channel,
                                  paymentDate: bookedOn(),
                                  valueDate: offerAlternative
                                      ? paymentDate
                                      : null,
                                  description: descCtrl.text.trim().isEmpty
                                      ? null
                                      : descCtrl.text.trim(),
                                  settlesOwnerCapitalDues:
                                      settlesOwnerCapitalDues,
                                );
                          } on ApiException catch (error) {
                            if (!ctx.mounted) return;
                            if (error.statusCode == 409 &&
                                (PeriodRefusalCatalogue.parseCode(error.code) ??
                                        PeriodRefusalCatalogue.parseCode(
                                          error.message,
                                        )) ==
                                    PeriodRefusalCode.rc1) {
                              setDialogState(() {
                                saving = false;
                                offerAlternative = true;
                              });
                              return;
                            }
                            rethrow;
                          }

                          if (!ctx.mounted) return;
                          // A refusal keeps the form and what was typed (#1761).
                          final refused = controller
                              .paymentsController
                              .manualPaymentRefused;
                          if (receipt == null && refused) {
                            setDialogState(() => saving = false);
                            SpToast.error(
                              ctx,
                              controller.paymentsController.manualPaymentError!,
                            );
                            return;
                          }
                          Navigator.pop(ctx);
                          if (!context.mounted) return;
                          if (receipt == null) {
                            SpToast.error(
                              context,
                              controller
                                      .paymentsController
                                      .manualPaymentError ??
                                  'Tahsilat doğrulanamadı. Tekrar denemeden önce borcu ve makbuzları kontrol edin.',
                            );
                            return;
                          }
                          onSaved?.call();
                          await PaymentTrackingReceiptActions.openReceiptViewer(
                            context,
                            controller: controller,
                            identifier: receipt.receiptNumber,
                            confirmedReceipt: receipt,
                          );
                        },
                  child: Text(
                    saving
                        ? 'Kaydediliyor…'
                        : offerAlternative
                        ? 'Bugünün tarihiyle kaydet'
                        : 'Tahsilatı Kaydet & Makbuz Üret',
                  ),
                ),
              ],
            ),
            child: AbsorbPointer(
              absorbing: saving,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (targetPeriod != null &&
                        closedMonthNotice(
                              controller.duesPeriods,
                              targetPeriod,
                              offerAlternative ? siteToday : paymentDate,
                            ) !=
                            null) ...[
                      testId(
                        'payment_manual_closed_month',
                        SpGuidanceCard(
                          icon: Icons.lock_outline,
                          tone: SpTone.warning,
                          title: 'Kapalı dönem',
                          message: closedMonthNotice(
                            controller.duesPeriods,
                            targetPeriod,
                            offerAlternative ? siteToday : paymentDate,
                          )!,
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (!targeted || initialUnitId == null) ...[
                      const Text(
                        'Daire Seçimi',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      testId(
                        'payment_manual_unit',
                        DropdownButtonFormField<String>(
                          key: const Key('payment_manual_unit'),
                          initialValue: unitId,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                          ),
                          items: units.entries
                              .map(
                                (unit) => DropdownMenuItem(
                                  value: unit.key,
                                  child: testId(
                                    'payment_manual_unit_option_${unitNumbers[unit.key]}',
                                    Text(unit.value),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (value) => setDialogState(() {
                            final previousUnitId = unitId;
                            unitId = value ?? unitId;
                            if (!targeted &&
                                targetExpenseType != null &&
                                unitId != previousUnitId &&
                                amountCtrl.text == prefill) {
                              amountCtrl.clear();
                              prefill = autoAmount = '';
                            }
                            selectDebtor();
                          }),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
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
                          hintText: '0,00',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    testId(
                      'payment_manual_date',
                      SpEffectiveDateField(
                        key: const Key('payment_manual_date'),
                        label: 'Tahsilat Tarihi',
                        value: paymentDate,
                        lastDate: siteToday,
                        onChanged: (date) => setDialogState(() {
                          paymentDate = date;
                          offerAlternative = false;
                          if (amountCtrl.text == autoAmount) {
                            amountCtrl.text = autoAmount = prefill;
                          }
                        }),
                      ),
                    ),
                    if (offerAlternative)
                      Text(
                        PeriodRefusalCatalogue.forCode(
                          PeriodRefusalCode.rc1,
                          period:
                              '${paymentDate.year}-${paymentDate.month.toString().padLeft(2, '0')}',
                          valueDate: formatEffectiveDate(paymentDate),
                        ).messageTr,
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
                          helperText:
                              'Boş bırakılırsa dairenin kayıtlı kat maliki veya kiracısı yazılır.',
                          helperMaxLines: 2,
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
                              Text(
                                targeted ? 'Borçlu Rolü' : 'Ödeyen Rolü',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 6),
                              KeyedSubtree(
                                key: ValueKey(unitId),
                                child: testId(
                                  'payment_manual_role',
                                  Builder(
                                    builder: (context) {
                                      final collectableDueIds =
                                          flatsById[unitId]
                                              ?.collectableDueIds ??
                                          const {};
                                      return DropdownButtonFormField<String>(
                                        key: const Key('payment_manual_role'),
                                        initialValue: role,
                                        hint: const Text('Rol seçin'),
                                        decoration: const InputDecoration(
                                          border: OutlineInputBorder(),
                                        ),
                                        items: [
                                          if (targeted
                                              ? collectableDueIds.containsKey(
                                                  'TENANT',
                                                )
                                              : offersTenant())
                                            DropdownMenuItem(
                                              value: 'TENANT',
                                              child: testId(
                                                'payment_manual_role_option_tenant',
                                                const Text('Kiracı'),
                                              ),
                                            ),
                                          if (!targeted ||
                                              collectableDueIds.containsKey(
                                                'OWNER',
                                              ))
                                            DropdownMenuItem(
                                              value: 'OWNER',
                                              child: testId(
                                                'payment_manual_role_option_owner',
                                                const Text('Kat Maliki'),
                                              ),
                                            ),
                                        ],
                                        onChanged:
                                            targeted &&
                                                collectableDueIds.length == 1
                                            ? null
                                            : (v) => setDialogState(
                                                () => role = v,
                                              ),
                                      );
                                    },
                                  ),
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
                                initialValue: channel,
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
                    ManualPaymentPreviewPanel(
                      // The targeted month already has its notice at the top.
                      closedNotice: (periods) => closedMonthsNotice(
                        controller.duesPeriods,
                        periods.where((period) => period != targetPeriod),
                        offerAlternative ? siteToday : paymentDate,
                      ),
                      changes: Listenable.merge([amountCtrl, nameCtrl]),
                      signature: () => [
                        unitId,
                        role,
                        amountCtrl.text,
                        payerName(),
                        channel,
                        paymentDate,
                        offerAlternative,
                        settlesOwnerCapitalDues,
                        targetExpenseType,
                      ].join('|'),
                      load: () {
                        final amount = MoneyInput.parse(amountCtrl.text).amount;
                        if (role == null ||
                            amount == null ||
                            validateMoneyInput(amountCtrl.text) != null) {
                          return Future.value();
                        }
                        return controller.paymentsController
                            .previewManualPayment(
                              unitId: unitId,
                              amount: amount,
                              payerName: payerName(),
                              payerRole: role!,
                              siteId: siteId,
                              targetPeriod: targetPeriod,
                              targetDueIds:
                                  flatsById[unitId]?.collectableDueIds[role] ??
                                  const [],
                              targetExpenseType: targetExpenseType,
                              paymentChannel: channel,
                              paymentDate: bookedOn(),
                              valueDate: offerAlternative ? paymentDate : null,
                              settlesOwnerCapitalDues: settlesOwnerCapitalDues,
                            );
                      },
                      // The late fee depends on the date: a pre-filled
                      // amount follows what was owed on that day.
                      onExcess: (excess) {
                        final amount = MoneyInput.parse(amountCtrl.text).amount;
                        if (!targeted ||
                            amountCtrl.text != autoAmount ||
                            amount == null ||
                            amount <= excess) {
                          return;
                        }
                        amountCtrl.text = autoAmount = (amount - excess)
                            .toStringAsFixed(2)
                            .replaceAll('.', ',');
                      },
                      onClosedMonth: () {
                        if (!ctx.mounted || offerAlternative) return;
                        setDialogState(() => offerAlternative = true);
                      },
                    ),
                    if (!targeted && role == 'TENANT')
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
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    await Navigator.of(context).push(route);
    await route.completed;
    amountCtrl.dispose();
    nameCtrl.dispose();
    descCtrl.dispose();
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
                    onPressed: sending ? null : () async {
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

                      final unit = units
                          .where((u) => u.unitId == unitId)
                          .firstOrNull;
                      if (unit == null) return;
                      if (amt > unit.advanceBalance) {
                        setDialogState(() => transferError =
                            'Tutar dairenin avans bakiyesini aşamaz (${formatTry(unit.advanceBalance)}).');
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
                      final res = await controller.executeInterLedgerTransfer(
                        unitId: unit.unitId,
                        amount: amt,
                        note: note.isEmpty ? null : note,
                      );

                      if (!ctx.mounted) return;
                      if (res == null) {
                        setDialogState(() {
                          sending = false;
                          transferError = controller.paymentsController.interLedgerError ??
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
}
