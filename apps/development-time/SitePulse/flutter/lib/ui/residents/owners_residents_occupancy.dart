part of 'owners_residents_module_page.dart';

/// Move-in, move-out, ownership transfer, unit history, IBAN details and archiving.
extension _OccupancyActions on _OwnersResidentsModulePageState {
  /// The server's refusal in Turkish.
  String _refusalReason(String? message) =>
      AppStrings.localizedErrorMessage(null, fallback: message);

  Widget _serverDatePlaceholder({
    required bool loading,
    required String label,
    required String? error,
  }) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      errorText: error,
      errorMaxLines: 3,
    ),
    child: Text(loading ? 'Sunucu tarihi yükleniyor…' : 'Sunucunun bugünü'),
  );

  Widget _transitionComplete(
    BuildContext ctx, {
    required String title,
    required String detail,
    Widget? action,
  }) => AppFullscreenPage(
    title: title,
    bottomBar: AppFullscreenPage.buildBottomBar(
      context: ctx,
      children: [
        testId(
          'module_occupancy_complete_close_btn',
          ElevatedButton(
            key: const Key('module_occupancy_complete_close_btn'),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Kapat'),
          ),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(detail),
        if (action != null) ...[const SizedBox(height: 16), action],
      ],
    ),
  );

  Future<void> _inviteTenant(BuildContext ctx, HomeOwnerItem ho) async {
    if (ho.siteId.isEmpty) {
      SpToast.error(ctx, 'Davet oluşturmak için site seçin.');
      return;
    }
    final residents = widget.controller.residentsController;
    final ok = await residents.generateSiteInviteLink(siteId: ho.siteId);
    final invite = residents.unitInviteInfo;
    residents.clearInviteInfo();
    if (!ctx.mounted) return;
    if (!ok || invite == null) {
      SpToast.error(
        ctx,
        residents.inviteErrorMessage ?? 'Davet bağlantısı oluşturulamadı.',
      );
      return;
    }
    showInviteDialog(ctx, invite);
  }

  void _openMoveOut(HomeOwnerItem ho) {
    final notesCtrl = TextEditingController();
    final advanceAmountCtrl = TextEditingController();
    final Future<ResidentStatement>? statementFuture = ho.isTenantOccupied
        ? widget.paymentsRepository
              .statement(ho.unitId)
              .then(
                (statement) => statement,
                onError: (Object error, StackTrace stackTrace) {
                  AppLogger.warn(
                    'Unable to load tenant debt for move-out',
                    tag: 'Residents',
                    error: error,
                    context: {'unit_id': ho.unitId},
                  );
                  Error.throwWithStackTrace(error, stackTrace);
                },
              )
        : null;
    final stateFuture = widget.controller.fetchOccupancyState(ho.unitId);
    DateTime? pickedDate;
    DateTime? serverToday;
    String? dateError;
    var settlementChoice = AdvanceExitSettlementChoice.keep;
    final settlementRequestKey =
        '${ho.unitId}-${DateTime.now().microsecondsSinceEpoch}';
    Decimal? settlementAmount;
    var isSubmitting = false;
    var moveOutCompleted = false;
    DateTime? savedMoveOutDate;
    var completed = false;
    var completionDetail = '';
    AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => FutureBuilder<UnitOccupancyState?>(
        future: stateFuture,
        builder: (ctx, stateSnapshot) => StatefulBuilder(
          builder: (ctx, setMoveOutState) {
            serverToday = stateSnapshot.data?.today;
            final effectiveDate = pickedDate ?? serverToday;
            if (completed) {
              return _transitionComplete(
                ctx,
                title: 'Tahliye tamamlandı',
                detail: completionDetail,
              );
            }
            return AppFullscreenPage(
              title: 'Sakin Ayrılışı (Tahliye)',
              subtitle: '${blockLabel(ho.block)} Daire ${ho.unitNo}',
              bottomBar: AppFullscreenPage.buildBottomBar(
                context: ctx,
                children: [
                  OutlinedButton(
                    onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                    child: const Text(AppStrings.cancel),
                  ),
                  testId(
                    'module_confirm_move_out_btn',
                    ElevatedButton(
                      key: const Key('module_confirm_move_out_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.warningFill,
                        foregroundColor: Colors.white,
                      ),
                      onPressed:
                          isSubmitting ||
                              stateSnapshot.connectionState !=
                                  ConnectionState.done
                          ? null
                          : () async {
                              if (settlementChoice !=
                                      AdvanceExitSettlementChoice.keep &&
                                  (settlementAmount == null ||
                                      settlementAmount! <= Decimal.zero)) {
                                SpToast.error(
                                  ctx,
                                  'İade veya aktarım için geçerli bir tutar girin.',
                                );
                                return;
                              }
                              setMoveOutState(() => isSubmitting = true);
                              if (!moveOutCompleted) {
                                final result = await widget.controller
                                    .applyOccupancyTransition(
                                      ho.unitId,
                                      command: OccupancyCommand.moveOut,
                                      notes: notesCtrl.text.trim(),
                                      effectiveDate: effectiveDate,
                                    );
                                if (!result.ok) {
                                  if (ctx.mounted) {
                                    final reason = _refusalReason(
                                      result.message,
                                    );
                                    setMoveOutState(() {
                                      isSubmitting = false;
                                      dateError =
                                          reason.startsWith('Geçerlilik')
                                          ? reason
                                          : null;
                                    });
                                    SpToast.error(
                                      ctx,
                                      'Tahliye işlemi kaydedilemedi. $reason',
                                    );
                                  }
                                  return;
                                }
                                savedMoveOutDate = effectiveDate;
                                moveOutCompleted = true;
                              }
                              var settlementMessage = '';
                              if (settlementChoice !=
                                  AdvanceExitSettlementChoice.keep) {
                                final requestError =
                                    await _requestTenantSettlement(
                                      ho,
                                      choice: settlementChoice,
                                      amount: settlementAmount!,
                                      requestKey: settlementRequestKey,
                                      note: notesCtrl.text.trim(),
                                    );
                                settlementMessage = requestError == null
                                    ? ' İade/aktarım talebi ikinci yetkili onayına gönderildi.'
                                    : ' Tahliye kaydedildi, ancak avans talebi oluşturulamadı: $requestError';
                                if (requestError != null) {
                                  if (ctx.mounted) {
                                    setMoveOutState(() => isSubmitting = false);
                                    SpToast.error(
                                      ctx,
                                      'Tahliye kaydedildi. Avans talebi oluşturulamadı: $requestError',
                                    );
                                  }
                                  return;
                                }
                              }
                              if (ctx.mounted) {
                                setMoveOutState(() {
                                  completed = true;
                                  completionDetail =
                                      '${ho.activeResponsibleResidentName} için tahliye kaydedildi. '
                                      'Geçerlilik tarihi: ${savedMoveOutDate == null ? 'Sunucu tarihi' : formatEffectiveDate(savedMoveOutDate!)}.'
                                      "${settlementChoice == AdvanceExitSettlementChoice.keep ? ' Avans iade veya aktarım talebi oluşturulmadı.' : ' ${settlementChoice == AdvanceExitSettlementChoice.payout ? 'İade' : 'Aktarım'} talebi: ${formatTry(settlementAmount!)}.$settlementMessage'}";
                                });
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
                          : const Text('Tahliyeyi Onayla'),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ayrılan Sakin: ${ho.activeResponsibleResidentName}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (ho.isTenantOccupied)
                    TenantExitSection(statement: statementFuture!),
                  const SizedBox(height: 12),
                  if (moveOutCompleted)
                    const Text(
                      'Tahliye kaydedildi. Avans talebini yeniden deneyebilirsiniz.',
                    ),
                  AbsorbPointer(
                    absorbing: moveOutCompleted || isSubmitting,
                    child: testId(
                      'module_move_out_effective_date',
                      effectiveDate == null
                          ? _serverDatePlaceholder(
                              loading:
                                  stateSnapshot.connectionState !=
                                  ConnectionState.done,
                              label: 'Geçerlilik Tarihi',
                              error: dateError,
                            )
                          : SpEffectiveDateField(
                              key: const Key('module_move_out_effective_date'),
                              value: effectiveDate,
                              lastDate: serverToday,
                              errorText: dateError,
                              onChanged: (d) => setMoveOutState(() {
                                pickedDate = d;
                                dateError = null;
                              }),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (statementFuture != null)
                    _tenantAdvanceFields(
                      statementFuture,
                      choice: settlementChoice,
                      onChoiceChanged: (choice) =>
                          setMoveOutState(() => settlementChoice = choice),
                      amountController: advanceAmountCtrl,
                      onAmountChanged: (amount) =>
                          setMoveOutState(() => settlementAmount = amount),
                    ),
                  const SizedBox(height: 12),
                  TextFormField(
                    textInputAction: TextInputAction.newline,
                    controller: notesCtrl,
                    enabled: !moveOutCompleted && !isSubmitting,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Tahliye Notları / Anahtar Teslim Durumu',
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// Refund or transfer of the departing tenant's credit, from their own
  /// statement section, never the flat's total.
  Widget _tenantAdvanceFields(
    Future<ResidentStatement> statement, {
    required AdvanceExitSettlementChoice choice,
    required ValueChanged<AdvanceExitSettlementChoice> onChoiceChanged,
    required TextEditingController amountController,
    required ValueChanged<Decimal?> onAmountChanged,
  }) => FutureBuilder<ResidentStatement>(
    future: statement,
    builder: (context, snapshot) => AdvanceExitSettlementFields(
      advanceBalance:
          snapshot.data?.debtors
              .where((d) => d.debtorType == 'TENANT' && !d.isFormer)
              .firstOrNull
              ?.advanceBalance ??
          Decimal.zero,
      choice: choice,
      onChoiceChanged: onChoiceChanged,
      sourceDebtor: 'TENANT',
      amountController: amountController,
      onAmountChanged: onAmountChanged,
    ),
  );

  Future<String?> _requestTenantSettlement(
    HomeOwnerItem ho, {
    required AdvanceExitSettlementChoice choice,
    required Decimal amount,
    required String requestKey,
    String note = '',
  }) => widget.controller.requestAdvanceExitSettlement(
    unitId: ho.unitId,
    kind: choice == AdvanceExitSettlementChoice.payout ? 'PAYOUT' : 'TRANSFER',
    sourceDebtor: 'TENANT',
    requestKey: requestKey,
    amount: amount,
    beneficiaryName: ho.tenantFullName ?? ho.activeResponsibleResidentName,
    beneficiaryPersonId: ho.tenantPersonId,
    targetDebtor: choice == AdvanceExitSettlementChoice.transfer
        ? 'OWNER'
        : null,
    note: note,
  );

  /// The tenant form for T2 (vacant unit), C1 (replace the tenant) and C2 (the
  /// owner rents the unit out). An owner never moves in through this form:
  /// that is [_openOwnerMoveIn], which takes no person data (STORY-08-06).
  void _openMoveIn(
    HomeOwnerItem ho, {
    OccupancyCommand command = OccupancyCommand.tenantMoveIn,
  }) {
    PersonRef? person;
    bool isSaving = false;
    final replaces = command == OccupancyCommand.replaceTenant;
    final Future<ResidentStatement>? statementFuture = replaces
        ? widget.paymentsRepository.statement(ho.unitId)
        : null;
    final stateFuture = widget.controller.fetchOccupancyState(ho.unitId);
    DateTime? pickedDate;
    DateTime? serverToday;
    String? dateError;
    var settlementChoice = AdvanceExitSettlementChoice.keep;
    Decimal? settlementAmount;
    var transitionDone = false;
    DateTime? savedMoveInDate;
    var completed = false;
    var completionDetail = '';
    final advanceAmountCtrl = TextEditingController();
    final settlementRequestKey =
        '${ho.unitId}-${DateTime.now().microsecondsSinceEpoch}';

    final title = switch (command) {
      OccupancyCommand.replaceTenant => 'Kiracı Değişikliği',
      OccupancyCommand.ownerRentsOut => 'Daireyi Kiraya Ver',
      _ => 'Kiracı Girişi',
    };
    final settlementNote = switch (command) {
      OccupancyCommand.replaceTenant =>
        'Mevcut kiracı ${ho.tenantFullName ?? ''} aynı gün tahliye edilir ve çıkış bakiyesi kaydedilir.',
      OccupancyCommand.ownerRentsOut =>
        'Kat maliki ${ho.ownerFullName} daireden ayrılır; tapu sahibi değişmez.',
      _ =>
        'Kat maliki ${ho.ownerFullName} olarak kalır; kiracı yalnızca daireye taşınır.',
    };

    AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => FutureBuilder<UnitOccupancyState?>(
        future: stateFuture,
        builder: (context, stateSnapshot) => StatefulBuilder(
          builder: (context, setDlgState) {
            serverToday = stateSnapshot.data?.today;
            final effectiveDate = pickedDate ?? serverToday;
            if (completed) {
              return _transitionComplete(
                ctx,
                title: 'Kiracı girişi tamamlandı',
                detail: completionDetail,
                action:
                    widget.controller.userSession.role == UserRole.siteManager
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Site davet bağlantısı kiracıya gönderilebilir. '
                            'Kayıt başvurusu yönetici onayı gerektirir.',
                          ),
                          const SizedBox(height: 8),
                          testId(
                            'module_invite_tenant_btn',
                            OutlinedButton.icon(
                              key: const Key('module_invite_tenant_btn'),
                              onPressed: () => _inviteTenant(ctx, ho),
                              icon: const Icon(Icons.share_outlined),
                              label: const Text('Uygulama daveti oluştur'),
                            ),
                          ),
                        ],
                      )
                    : null,
              );
            }
            return AppFullscreenPage(
              title: title,
              subtitle: '${blockLabel(ho.block)} Daire ${ho.unitNo}',
              bottomBar: AppFullscreenPage.buildBottomBar(
                context: ctx,
                children: [
                  OutlinedButton(
                    onPressed: isSaving ? null : () => Navigator.pop(ctx),
                    child: const Text(AppStrings.cancel),
                  ),
                  testId(
                    'module_confirm_move_in_btn',
                    ElevatedButton(
                      key: const Key('module_confirm_move_in_btn'),
                      onPressed:
                          isSaving ||
                              stateSnapshot.connectionState !=
                                  ConnectionState.done
                          ? null
                          : () async {
                              final messenger = ScaffoldMessenger.of(
                                this.context,
                              );
                              if (person == null) {
                                messenger.showSnackBar(
                                  spSnackBar(
                                    kind: ToastKind.warning,
                                    content: const Text(
                                      'İşlem için bir kişi seçin veya oluşturun.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              final settles =
                                  settlementChoice !=
                                  AdvanceExitSettlementChoice.keep;
                              if (settles &&
                                  (settlementAmount == null ||
                                      settlementAmount! <= Decimal.zero)) {
                                SpToast.error(
                                  ctx,
                                  'İade veya aktarım için geçerli bir tutar girin.',
                                );
                                return;
                              }
                              setDlgState(() => isSaving = true);
                              if (!transitionDone) {
                                final result = await widget.controller
                                    .applyOccupancyTransition(
                                      ho.unitId,
                                      command: command,
                                      person: person,
                                      // Omitted until the server's date is
                                      // known: the server then uses its today.
                                      effectiveDate: pickedDate ?? serverToday,
                                    );
                                if (!ctx.mounted) return;
                                if (!result.ok) {
                                  setDlgState(() => isSaving = false);
                                  final reason = result.message == null
                                      ? 'Giriş kaydedilemedi. Bilgileri kontrol edip tekrar deneyin.'
                                      : _refusalReason(result.message);
                                  setDlgState(
                                    () => dateError =
                                        reason.startsWith('Geçerlilik')
                                        ? reason
                                        : null,
                                  );
                                  messenger.showSnackBar(
                                    spSnackBar(
                                      kind: ToastKind.error,
                                      content: Text(reason),
                                    ),
                                  );
                                  return;
                                }
                                savedMoveInDate = effectiveDate;
                                transitionDone = true;
                              }
                              if (settles) {
                                final requestError =
                                    await _requestTenantSettlement(
                                      ho,
                                      choice: settlementChoice,
                                      amount: settlementAmount!,
                                      requestKey: settlementRequestKey,
                                    );
                                if (!ctx.mounted) return;
                                if (requestError != null) {
                                  setDlgState(() => isSaving = false);
                                  SpToast.error(
                                    ctx,
                                    'Giriş kaydedildi. Avans talebi oluşturulamadı: $requestError',
                                  );
                                  return;
                                }
                              }
                              if (!ctx.mounted) return;
                              setDlgState(() {
                                completed = true;
                                completionDetail =
                                    'Kiracı girişi kaydedildi. '
                                    'Taşınma tarihi: ${savedMoveInDate == null ? 'Sunucu tarihi' : formatEffectiveDate(savedMoveInDate!)}.'
                                    "${settles ? ' ${settlementChoice == AdvanceExitSettlementChoice.payout ? 'İade' : 'Aktarım'} talebi: ${formatTry(settlementAmount!)}. İkinci yetkili onayına gönderildi.' : ''}";
                              });
                            },
                      child: const Text('Girişi Tamamla'),
                    ),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      settlementNote,
                      style: TextStyle(
                        color: AppColors.textSecondary(ctx),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (transitionDone)
                      const Text(
                        'Giriş kaydedildi. Avans talebini yeniden deneyebilirsiniz.',
                      ),
                    AbsorbPointer(
                      absorbing: transitionDone || isSaving,
                      child: testId(
                        replaces
                            ? 'module_tenant_change_effective_date'
                            : 'module_move_in_effective_date',
                        effectiveDate == null
                            ? _serverDatePlaceholder(
                                loading:
                                    stateSnapshot.connectionState !=
                                    ConnectionState.done,
                                label: replaces
                                    ? 'Geçerlilik Tarihi'
                                    : 'Taşınma Tarihi',
                                error: dateError,
                              )
                            : SpEffectiveDateField(
                                key: Key(
                                  replaces
                                      ? 'module_tenant_change_effective_date'
                                      : 'module_move_in_effective_date',
                                ),
                                label: replaces
                                    ? 'Geçerlilik Tarihi'
                                    : 'Taşınma Tarihi',
                                value: effectiveDate,
                                lastDate: serverToday,
                                errorText: dateError,
                                onChanged: (d) => setDlgState(() {
                                  pickedDate = d;
                                  dateError = null;
                                }),
                              ),
                      ),
                    ),
                    if (statementFuture != null) ...[
                      const SizedBox(height: 12),
                      TenantExitSection(statement: statementFuture),
                      const SizedBox(height: 12),
                      _tenantAdvanceFields(
                        statementFuture,
                        choice: settlementChoice,
                        onChoiceChanged: (choice) =>
                            setDlgState(() => settlementChoice = choice),
                        amountController: advanceAmountCtrl,
                        onAmountChanged: (amount) =>
                            setDlgState(() => settlementAmount = amount),
                      ),
                    ],
                    const SizedBox(height: 16),
                    AbsorbPointer(
                      absorbing: transitionDone || isSaving,
                      child: SpPersonField(
                        repository: widget.personRepository,
                        roleContext: 'tenant',
                        unitId: ho.unitId,
                        value: person,
                        onChanged: (value) => setDlgState(() => person = value),
                        id: 'module_move_in_pick_existing_btn',
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// T3 owner move-in or C3 owner takes the unit back: a confirmation naming
  /// the owner on record, with no person fields. With several owners the
  /// manager picks one of them (decision A1).
  void _openOwnerMoveIn(
    HomeOwnerItem ho, {
    OccupancyCommand command = OccupancyCommand.ownerMoveIn,
  }) {
    final stateFuture = widget.controller.fetchOccupancyState(ho.unitId);
    int? selectedOwner;
    DateTime? pickedDate;
    bool isSaving = false;
    final takesBack = command == OccupancyCommand.ownerTakesBack;

    AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => FutureBuilder<UnitOccupancyState?>(
        future: stateFuture,
        builder: (context, snapshot) {
          final state = snapshot.data ?? UnitOccupancyState.fromHomeOwner(ho);
          final owners = state.owners;
          final loading = snapshot.connectionState == ConnectionState.waiting;
          return StatefulBuilder(
            builder: (context, setDlgState) {
              final ownerId =
                  selectedOwner ??
                  (owners.length == 1 ? owners.first.personId : null);
              final ownerName = owners
                  .where((o) => o.personId == ownerId)
                  .map((o) => o.fullName)
                  .firstOrNull;
              final canConfirm =
                  !loading &&
                  !isSaving &&
                  (owners.length == 1 || ownerId != null);
              return AppFullscreenPage(
                title: takesBack
                    ? 'Kat Maliki Daireyi Geri Alsın'
                    : 'Kat Maliki Taşınsın',
                subtitle: '${blockLabel(ho.block)} Daire ${ho.unitNo}',
                bottomBar: AppFullscreenPage.buildBottomBar(
                  context: ctx,
                  children: [
                    OutlinedButton(
                      onPressed: isSaving ? null : () => Navigator.pop(ctx),
                      child: const Text(AppStrings.cancel),
                    ),
                    testId(
                      'module_confirm_owner_move_in_btn',
                      ElevatedButton(
                        key: const Key('module_confirm_owner_move_in_btn'),
                        onPressed: !canConfirm
                            ? null
                            : () async {
                                final messenger = ScaffoldMessenger.of(
                                  this.context,
                                );
                                setDlgState(() => isSaving = true);
                                final result = await widget.controller
                                    .applyOccupancyTransition(
                                      ho.unitId,
                                      command: command,
                                      effectiveDate: pickedDate,
                                      ownerPersonId: owners.length > 1
                                          ? ownerId
                                          : null,
                                    );
                                if (!ctx.mounted) return;
                                setDlgState(() => isSaving = false);
                                if (!result.ok) {
                                  messenger.showSnackBar(
                                    spSnackBar(
                                      kind: ToastKind.error,
                                      content: Text(
                                        result.message ??
                                            'Kat maliki girişi kaydedilemedi.',
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                Navigator.pop(ctx);
                                SpToast.showOn(
                                  messenger,
                                  '${ownerName ?? 'Kat maliki'} daireye taşındı.',
                                  ToastKind.success,
                                );
                              },
                        child: const Text('Onayla'),
                      ),
                    ),
                  ],
                ),
                child: loading
                    ? const SpSkeletonList()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: testId(
                              'module_owner_move_in_effective_date',
                              SpEffectiveDateField(
                                key: const Key(
                                  'module_owner_move_in_effective_date',
                                ),
                                label: 'Taşınma Tarihi',
                                value: pickedDate ?? state.today ?? DateTime.now(),
                                onChanged: (d) =>
                                    setDlgState(() => pickedDate = d),
                              ),
                            ),
                          ),
                          if (takesBack)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                'Kiracı ${ho.tenantFullName ?? ''} aynı gün tahliye edilir ve çıkış bakiyesi kaydedilir.',
                                style: TextStyle(
                                  color: AppColors.textSecondary(ctx),
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          if (owners.isEmpty)
                            Text(
                              'Bu dairenin kayıtlı kat maliki yok. Önce kat malikini kaydedin.',
                              style: TextStyle(
                                color: AppColors.dangerText(ctx),
                                fontSize: 13,
                              ),
                            )
                          else if (owners.length == 1)
                            testId(
                              'module_owner_move_in_owner_name',
                              Text(
                                '${owners.first.fullName} daireye taşınacak. Kat maliki değişmez; yeni bir malik yalnızca tapu devri ile kaydedilir.',
                                style: TextStyle(
                                  color: AppColors.textPrimary(ctx),
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            )
                          else ...[
                            Text(
                              'Daireye taşınacak kat malikini seçin. Kat maliki değişmez.',
                              style: TextStyle(
                                color: AppColors.textPrimary(ctx),
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 8),
                            for (final owner in owners)
                              testId(
                                'module_owner_move_in_option_${owner.personId}',
                                RadioListTile<int>(
                                  value: owner.personId,
                                  groupValue: ownerId,
                                  onChanged: (v) =>
                                      setDlgState(() => selectedOwner = v),
                                  title: Text(owner.fullName),
                                  subtitle: Text(
                                    'Hisse: %${owner.sharePercentage}',
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
              );
            },
          );
        },
      ),
    );
  }
}
