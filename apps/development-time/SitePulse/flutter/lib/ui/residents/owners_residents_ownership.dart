part of 'owners_residents_module_page.dart';

/// Changing who owns a unit, and removing a unit.
extension _OwnershipActions on _OwnersResidentsModulePageState {
  Future<void> _openTransferOwnership(HomeOwnerItem ho) async {
    final today = (await widget.controller.fetchOccupancyState(ho.unitId))?.today;
    if (!mounted) return;
    if (today == null) {
      SpToast.error(context, 'Sunucu tarihi alınamadı. Lütfen tekrar deneyin.');
      return;
    }
    PersonRef? newOwner;
    final notesCtrl = TextEditingController();
    final advanceAmountCtrl = TextEditingController();
    bool isSubmitting = false;
    // Null until the manager picks a day: the server then books its own today.
    DateTime? transferDate;
    bool newOwnerMovesIn = false;
    bool sellerPaysRemaining = false;
    bool attemptedValidation = false;
    final sellerPaysReasonCtrl = TextEditingController();
    var settlementChoice = AdvanceExitSettlementChoice.keep;
    const sourceDebtor = 'OWNER';
    final settlementRequestKey =
        '${ho.unitId}-${DateTime.now().microsecondsSinceEpoch}';
    Decimal? settlementAmount;
    SaleClearance? clearance;
    var transferCompleted = false;
    var transferMessage = '';
    var pendingSplitApproval = false;
    ScaffoldFeatureController<SnackBar, SnackBarClosedReason>?
    formToastController;
    var popped = false;

    void showFormToast(BuildContext target, String message, ToastKind kind) {
      final controller = SpToast.show(target, message, kind);
      formToastController = controller;
      if (controller != null) {
        unawaited(
          controller.closed.whenComplete(() {
            if (identical(formToastController, controller)) {
              formToastController = null;
            }
          }),
        );
      }
    }

    void dismissFormToast() {
      final controller = formToastController;
      formToastController = null;
      controller?.close();
    }

    await AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          return PopScope(
            canPop: !isSubmitting,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) dismissFormToast();
            },
            child: AppFullscreenPage(
            title: 'Mülk Tapu Devri & Satış İşlemi',
            subtitle: unitLabel(ho.block, ho.unitNo),
            bottomBar: AppFullscreenPage.buildBottomBar(
              context: ctx,
              children: [
                OutlinedButton(
                  onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                  child: const Text(AppStrings.cancel),
                ),
                testId(
                  'module_confirm_transfer_ownership_btn',
                  ElevatedButton(
                    key: const Key('module_confirm_transfer_ownership_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.successFill,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: isSubmitting
                        ? null
                        : () async {
                            setDlgState(() => attemptedValidation = true);
                            if (newOwner == null ||
                                (sellerPaysRemaining &&
                                    sellerPaysReasonCtrl.text.trim().length < 5)) {
                              return;
                            }
                            if (settlementChoice !=
                                    AdvanceExitSettlementChoice.keep &&
                                (settlementAmount == null ||
                                    settlementAmount! <= Decimal.zero)) {
                              showFormToast(
                                ctx,
                                'İade veya aktarım için geçerli bir tutar girin.',
                                ToastKind.error,
                              );
                              return;
                            }
                            if (settlementChoice !=
                                    AdvanceExitSettlementChoice.keep &&
                                settlementAmount! > ho.advanceBalance) {
                              showFormToast(
                                ctx,
                                'Tutar avans bakiyesini aşamaz (${formatTry(ho.advanceBalance)}).',
                                ToastKind.error,
                              );
                              return;
                            }
                            dismissFormToast();
                            setDlgState(() => isSubmitting = true);
                            try {
                              final messenger = ScaffoldMessenger.maybeOf(
                                this.context,
                              );
                              if (!transferCompleted) {
                                final selected = newOwner!;
                                final details = selected.personId == null
                                    ? null
                                    : await widget.personRepository.getById(
                                        selected.personId!,
                                      );
                                if (details == null) {
                                  if (ctx.mounted) {
                                    showFormToast(
                                      ctx,
                                      'Kişi kartı yüklenemedi.',
                                      ToastKind.error,
                                    );
                                  }
                                  return;
                                }
                                if (!ctx.mounted) return;
                                final confirmed = await AppFullscreenPage
                                    .pushConfirmation(
                                      context: ctx,
                                      title: 'Mülk devrini onaylayın',
                                      message:
                                          '${unitLabel(ho.block, ho.unitNo)}\n'
                                          'Satıcı: ${ho.ownerFullName.isNotEmpty ? ho.ownerFullName : 'Bilinmiyor'}\n'
                                          'Alıcı: ${details.fullName}\n'
                                          'Tapu tarihi: ${DateFormat('dd.MM.yyyy').format(transferDate ?? today)}\n\n'
                                          'Bu işlem mülkiyeti değiştirir ve geri alınamaz.',
                                      confirmLabel: 'Devri Tamamla',
                                      confirmId: 'confirm_transfer_ownership',
                                      cancelId: 'cancel_transfer_ownership',
                                      confirmColor: AppColors.successFill,
                                    );
                                if (confirmed != true || !ctx.mounted) return;
                                // Ownership transfer is a sensitive action: the server asks for a
                                // recent password check, then the same request is retried once.
                                final res = await runWithStepUp(
                                  ctx,
                                  reason: 'Mülk malikini değiştiriyorsunuz. Devam etmek için kendi şifrenizi doğrulayın.',
                                  action: () =>
                                      widget.controller.transferUnitOwnership(
                                        unitId: ho.unitId,
                                        newOwnerName: details.fullName,
                                        newOwnerPhone: details.phone,
                                        newOwnerEmail: details.email,
                                        newOwner: selected,
                                        notes: notesCtrl.text.trim(),
                                        transferDate: transferDate,
                                        newOwnerMovesIn:
                                            ho.isOwnerOccupied &&
                                            newOwnerMovesIn,
                                        sellerPaysOverrideReason:
                                            sellerPaysRemaining
                                            ? sellerPaysReasonCtrl.text.trim()
                                            : null,
                                      ),
                                );
                                if (res == null) return;
                                if (res['success'] == false) {
                                  if (ctx.mounted) {
                                    showFormToast(
                                      ctx,
                                      res['needs_step_up'] == true
                                          ? 'Şifre doğrulaması gerekli. Devir yapılmadı.'
                                          : 'Hata: ${AppStrings.localizeBackendMessage(res['message'].toString())}',
                                      ToastKind.error,
                                    );
                                  }
                                  return;
                                }
                                transferCompleted = true;
                                transferMessage =
                                    (res['message'] == null ? null : AppStrings.localizeBackendMessage(res['message'].toString())) ??
                                    'Mülk tapu devri başarıyla tamamlandı.';
                                if (res['seller_pays_override'] != null) {
                                  transferMessage += ' Satıcı öder talebi ikinci yetkili onayına gönderildi.';
                                }
                                final correctionRequests =
                                    (res['correction_requests'] as List?) ??
                                    const [];
                                pendingSplitApproval =
                                    correctionRequests.isNotEmpty;
                                if (correctionRequests.isNotEmpty) {
                                  final hasTransfer = correctionRequests.any(
                                    (c) => c is Map &&
                                        c['kind'] == 'RESPONSIBILITY_TRANSFER',
                                  );
                                  transferMessage += hasTransfer
                                      ? ' ${AppStrings.responsibilityTransferAwaitingApproval}'
                                      : ' Satış ayının aidat bölüşümü ikinci yetkili onayına gönderildi.';
                                }
                                final warnings =
                                    (res['warnings'] as List?)
                                        ?.map((w) => w.toString())
                                        .toList() ??
                                    const <String>[];
                                if (warnings.isNotEmpty) {
                                  transferMessage += ' ${warnings.join(' ')}';
                                }
                              }
                              if (settlementChoice !=
                                  AdvanceExitSettlementChoice.keep) {
                                final requestError = await widget.controller
                                    .requestAdvanceExitSettlement(
                                      unitId: ho.unitId,
                                      kind:
                                          settlementChoice ==
                                              AdvanceExitSettlementChoice.payout
                                          ? 'PAYOUT'
                                          : 'TRANSFER',
                                      sourceDebtor: sourceDebtor,
                                      requestKey: settlementRequestKey,
                                      amount: settlementAmount!,
                                      beneficiaryName: ho.ownerFullName,
                                      beneficiaryPersonId: ho.ownerPersonId,
                                      targetDebtor:
                                          settlementChoice ==
                                              AdvanceExitSettlementChoice
                                                  .transfer
                                          ? (sourceDebtor == 'OWNER'
                                                ? 'TENANT'
                                                : 'OWNER')
                                          : null,
                                      note: notesCtrl.text.trim(),
                                    );
                                if (requestError != null) {
                                  if (ctx.mounted) {
                                    showFormToast(
                                      ctx,
                                      'Devir tamamlandı. Avans talebini yeniden deneyin: $requestError',
                                      ToastKind.warning,
                                    );
                                  }
                                  return;
                                }
                                transferMessage += ' Avans talebi onay kuyruğuna gönderildi.';
                              }
                              if (!ctx.mounted) return;
                              formToastController = null;
                              popped = true;
                              Navigator.pop(ctx);
                              if (messenger != null) {
                                SpToast.showOn(
                                  messenger,
                                  transferMessage,
                                  ToastKind.success,
                                  action: pendingSplitApproval && mounted
                                      ? SnackBarAction(
                                          label: 'Bölüşüm onayını aç',
                                          onPressed: () => openFinanceHubSection(
                                            context,
                                            section: FinanceSection.corrections,
                                          ),
                                        )
                                      : null,
                                );
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                showFormToast(
                                  ctx,
                                  AppStrings.userErrorMessage(e),
                                  ToastKind.error,
                                );
                              }
                            } finally {
                              if (!popped && ctx.mounted) {
                                setDlgState(() => isSubmitting = false);
                              }
                            }
                          },
                    child: isSubmitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Text('Devri Onayla'),
                  ),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.teal.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.teal.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              SpIcons.info,
                              color: AppColors.accentGreen,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'KMK Uyarınca Mülk Devir Esasları',
                                style: TextStyle(
                                  color: AppColors.textPrimary(ctx),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '• Mevcut Kat Maliki: ${ho.ownerFullName.isNotEmpty ? ho.ownerFullName : "Bilinmiyor"}\n'
                          '• Eski malik hesabındaki avans, burada seçilen iade veya aktarım talebi için onay bekler.\n'
                          '• Yeni kat maliki tapu tescil tarihi itibarıyla tahakkuk edecek aidat ve demirbaşlardan sorumlu olur.\n'
                          '${ho.isTenantOccupied ? "• Dairedeki aktif kiracının (${ho.tenantFullName ?? 'Kiracı'}) sözleşmesi ve sorumluluğu aynen devam eder." : "• Daire mülk sahibi kullanımında görünmektedir."}',
                          style: TextStyle(
                            color: AppColors.textSecondary(ctx),
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // STORY-08-05: what stays with the seller and what goes to the buyer.
                  SaleClearancePanel(
                    unitId: ho.unitId,
                    effectiveDate: transferDate,
                    onLoaded: (value) {
                      if (ctx.mounted) setDlgState(() => clearance = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  testId(
                    'module_transfer_date',
                    SpEffectiveDateField(
                      key: const Key('module_transfer_date'),
                      label: 'Tapu Tescil Tarihi',
                      value: transferDate ?? today,
                      lastDate: today,
                      format: DateFormat('dd.MM.yyyy').format,
                      onChanged: (date) =>
                          setDlgState(() => transferDate = date),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Yeni Kat Maliki Bilgileri',
                    style: TextStyle(
                      color: AppColors.textPrimary(ctx),
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SpPersonField(
                    repository: widget.personRepository,
                    roleContext: 'owner',
                    unitId: ho.unitId,
                    value: newOwner,
                    onChanged: (value) => setDlgState(() => newOwner = value),
                    id: 'module_transfer_new_owner_name_input',
                  ),
                  if (attemptedValidation && newOwner == null)
                    Text(
                      'Yeni kat malikini seçin veya oluşturun.',
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  const SizedBox(height: 12),
                  AdvanceExitSettlementFields(
                    advanceBalance: ho.advanceBalance,
                    choice: settlementChoice,
                    onChoiceChanged: (choice) =>
                        setDlgState(() => settlementChoice = choice),
                    sourceDebtor: sourceDebtor,
                    amountController: advanceAmountCtrl,
                    onAmountChanged: (amount) =>
                        setDlgState(() => settlementAmount = amount),
                  ),
                  const SizedBox(height: 12),
                  // STORY-08-05: by default each later installment goes to the owner at accrual.
                  testId(
                    'module_transfer_seller_pays',
                    CheckboxListTile(
                      key: const Key('module_transfer_seller_pays'),
                      value: sellerPaysRemaining,
                      onChanged: (v) =>
                          setDlgState(() => sellerPaysRemaining = v ?? false),
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Kalan demirbaş taksitlerini satıcı öder',
                      ),
                      subtitle: const Text(
                        'İkinci bir yetkili onaylayana kadar varsayılan kural geçerli kalır.',
                      ),
                    ),
                  ),
                  if (sellerPaysRemaining)
                    testId(
                      'module_transfer_seller_pays_reason',
                      TextFormField(
                        textInputAction: TextInputAction.next,
                        key: const Key('module_transfer_seller_pays_reason'),
                        controller: sellerPaysReasonCtrl,
                        onChanged: (_) => setDlgState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Satıcı öder gerekçesi (satış sözleşmesi)',
                          border: const OutlineInputBorder(),
                          errorText: attemptedValidation &&
                                  sellerPaysReasonCtrl.text.trim().length < 5
                              ? 'Satıcı öder talebi için en az 5 karakterlik gerekçe girin.'
                              : null,
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  testId(
                    'module_transfer_notes_input',
                    TextFormField(
                      textInputAction: TextInputAction.newline,
                      key: const Key('module_transfer_notes_input'),
                      controller: notesCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Tapu Devir Notları / Noter Satış Bilgisi',
                        prefixIcon: Icon(Icons.note_alt_outlined, size: 18),
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // STORY-08-09: what happens to the occupancy at transfer.
                  if (ho.isOwnerOccupied) ...[
                    testId(
                      'module_transfer_new_owner_moves_in',
                      CheckboxListTile(
                        key: const Key('module_transfer_new_owner_moves_in'),
                        value: newOwnerMovesIn,
                        onChanged: (v) =>
                            setDlgState(() => newOwnerMovesIn = v ?? false),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Yeni kat maliki daireye taşınıyor'),
                        subtitle: const Text(
                          'İşaretlenmezse eski malik ayrılır ve daire boş kalır. '
                          'İşaretlenirse satış ayının açık işletme aidatı gün hesabıyla '
                          'bölüşülmek üzere ikinci yetkili onayına gönderilir.',
                        ),
                      ),
                    ),
                    if (newOwnerMovesIn && (transferDate ?? today).day > 1) ...[
                      const SizedBox(height: 8),
                      testId(
                        'module_transfer_split_notice',
                        SpGuidanceCard(
                          key: const Key('module_transfer_split_notice'),
                          icon: Icons.splitscreen_outlined,
                          tone: SpTone.info,
                          title: 'Satış ayının aidatı bölüşülecek',
                          message:
                              '${DateFormat('dd.MM.yyyy').format(transferDate ?? today)} tarihi için '
                              'satış ayının açık işletme aidatı gün hesabıyla satıcı ve alıcı '
                              'arasında bölüşülmek üzere ikinci yetkili onayına gönderilir. '
                              'Tahakkuk etmiş demirbaş taksitleri satıcıda kalır.'
                              '${switch (clearance?.saleMonthSplit) {
                                final split? => PresubmitStrings.transferSplitAmounts(
                                  oldOwnerDays: split.oldOwnerDays,
                                  oldOwnerAmount: formatTry(split.oldOwnerAmount),
                                  newOwnerDays: split.newOwnerDays,
                                  newOwnerAmount: formatTry(split.newOwnerAmount),
                                  totalAmount: formatTry(split.totalAmount),
                                  oldOwnerFee: switch (split.oldOwnerFee) {
                                    final fee? when fee > Decimal.zero =>
                                      formatTry(fee),
                                    _ => null,
                                  },
                                  oldOwnerTotal: formatTry(
                                    split.oldOwnerAmount +
                                        (split.oldOwnerFee ?? Decimal.zero),
                                  ),
                                ),
                                null => '',
                              }}',
                        ),
                      ),
                    ],
                  ]
                  else
                    Text(
                      ho.isTenantOccupied
                          ? 'Kiracılık devam eder; kira sözleşmesi tapu devrinden etkilenmez.'
                          : 'Daire boş kalır; yeni kat maliki daha sonra "Kat Maliki Taşınsın" ile taşınabilir.',
                      style: TextStyle(
                        color: AppColors.textSecondary(ctx),
                        fontSize: 12,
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
  }

  void _openDeleteUnit(HomeOwnerItem ho) async {
    // The command removes the whole flat, so the dialog names it and everyone
    // who is detached with it, not only the owner.
    // Match by person card; fall back to the name only when an id is unknown.
    bool isPerson(UnitResidentMember r, int? id, String? name) =>
        r.personId != null && id != null ? r.personId == id : r.fullName == name;
    final detached = [
      if (ho.ownerFullName.trim().isNotEmpty) 'Kat maliki: ${ho.ownerFullName}',
      if (ho.tenantFullName?.trim().isNotEmpty ?? false)
        'Kiracı: ${ho.tenantFullName}',
      for (final resident in ho.householdResidents)
        if (!isPerson(resident, ho.ownerPersonId, ho.ownerFullName) &&
            !isPerson(resident, ho.tenantPersonId, ho.tenantFullName))
          'Sakin: ${resident.fullName}',
    ];
    final confirmed = await AppFullscreenPage.pushConfirmation(
      context: context,
      title: 'Daireyi Sil',
      message: [
        '${unitLabel(ho.block, ho.unitNo)} tamamen silinecek.',
        if (detached.isNotEmpty)
          'Daireyle bağlantısı kaldırılacak kişiler:\n${detached.join('\n')}',
        'Silmek istediğinize emin misiniz?',
      ].join('\n\n'),
      confirmLabel: 'Evet, Sil',
    );
    if (confirmed == true) {
      final success = await widget.controller.deleteHomeOwner(
        unitId: ho.unitId,
      );
      if (mounted) {
        SpToast.show(
          context,
          success
              ? 'Daire silindi.'
              : (widget.controller.lastDeleteHomeOwnerError ??
                    'Daire silinirken bir hata oluştu.'),
          success ? ToastKind.success : ToastKind.error,
        );
      }
    }
  }
}
