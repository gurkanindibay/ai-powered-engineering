part of 'owners_residents_module_page.dart';

/// Registering a unit's owner, tenant and co-residents, and choosing the responsible payer.
extension _Registration on _OwnersResidentsModulePageState {
  void _showSelectPrimaryResponsibleDialog(HomeOwnerItem ho) {
    showResponsibleContactSelection(context, widget.controller, ho);
  }

  Future<void> _openAddResident(
    BuildContext context, {
    HomeOwnerItem? initialUnit,
    PersonSummary? initialOwner,
  }) async {
    final savedUnitId = await showAddResidentRegistrationPage(
      context,
      controller: widget.controller,
      personRepository: widget.personRepository,
      initialUnit: initialUnit,
      initialOwner: initialOwner,
    );
    if (savedUnitId != null && savedUnitId.isNotEmpty && mounted) {
      _highlightAndScrollToUnit(savedUnitId);
    }
  }
}

/// Opens the standalone fullscreen registration page for defining a unit's
/// owner, tenant, and co-residents, returning the affected `unitId` on save.
Future<String?> showAddResidentRegistrationPage(
  BuildContext context, {
  required DashboardController controller,
  required PersonRepository personRepository,
  HomeOwnerItem? initialUnit,
  PersonSummary? initialOwner,
}) async {
  final availableBlocks = controller.blocks;
  String normalizeBlock(String value) => value
      .toUpperCase()
      .replaceAll('BLOK', '')
      .replaceAll(RegExp(r'[^A-Z0-9]'), '');

  String selectedBlock = availableBlocks.isNotEmpty
      ? availableBlocks.first
      : 'A';
  if (initialUnit != null && initialUnit.block.trim().isNotEmpty) {
    final target = normalizeBlock(initialUnit.block);
    final matched = availableBlocks.where((b) => normalizeBlock(b) == target);
    selectedBlock = matched.isNotEmpty ? matched.first : initialUnit.block;
  }
  // The type the manager picked by hand, and the flat it was picked for
  // (null for a flat that does not exist yet).
  String? pickedHouseType;
  String? pickedForUnitId;

  final initialOwnerRef = initialOwner != null
      ? PersonRef.existing(initialOwner.personId)
      : null;
  PersonRef? ownerRef = initialOwnerRef;
  PersonRef? tenantRef;
  PersonSummary? ownerPerson = initialOwner;
  PersonSummary? tenantPerson;
  final initialUnitText = initialUnit != null && initialUnit.unitNo > 0
      ? initialUnit.unitNo.toString()
      : '';
  final initialLandShareText =
      // The field takes the flat's own share, not the displayed share/total.
      landShareValue(initialUnit?.landShare ?? '')?.toString() ?? '';
  final unitCtrl = TextEditingController(text: initialUnitText);
  final landShareCtrl = TextEditingController(text: initialLandShareText);

  // Dynamic co-residents (Hane Sakinleri / Birlikte İkamet Eden Bireyler)
  final pendingResidents = <_PendingResidentEntry>[];

  String occupancyStatus =
      'OWNER_OCCUPIED'; // 'OWNER_OCCUPIED', 'TENANT_OCCUPIED', 'VACANT'
  String? formError;

  /// The registered flat the block and number point at, if there is one.
  HomeOwnerItem? findUnit() {
    final unitNo = int.tryParse(unitCtrl.text.trim());
    final block = normalizeBlock(selectedBlock);
    final match = controller.homeOwners.where(
      (h) => h.unitNo == unitNo && normalizeBlock(h.block) == block,
    );
    return match.isNotEmpty ? match.first : initialUnit;
  }

  bool isDirty() =>
      pickedHouseType != null ||
      ownerRef != initialOwnerRef ||
      tenantRef != null ||
      pendingResidents.isNotEmpty ||
      unitCtrl.text.trim() != initialUnitText ||
      landShareCtrl.text.trim() != initialLandShareText;

  final savedUnitId = await AppFullscreenPage.push<String?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (context, setDlgState) {
        final currentBlocks = controller.blocks.isNotEmpty
            ? List<String>.from(controller.blocks)
            : ['A', 'B'];
        if (initialUnit != null && !currentBlocks.contains(selectedBlock)) {
          currentBlocks.insert(0, selectedBlock);
        } else if (!currentBlocks.contains(selectedBlock)) {
          selectedBlock = currentBlocks.first;
        }
        final currentHouseTypes = controller.houseTypes;
        HouseTypeTariff? tariffFor(String? typeName) =>
            currentHouseTypes.cast<HouseTypeTariff?>().firstWhere(
              (t) => t?.typeName.toLowerCase() == typeName?.toLowerCase(),
              orElse: () => null,
            );
        final existingUnit = findUnit();
        final storedType = existingUnit?.houseType?.trim();
        final ownType = storedType == null || storedType.isEmpty
            ? null
            : tariffFor(storedType)?.typeName ?? storedType;
        final picked = pickedForUnitId == existingUnit?.unitId
            ? pickedHouseType
            : null;
        // An existing flat shows its own type; only a new one is preselected.
        final shownHouseType =
            picked ??
            (existingUnit != null
                ? ownType
                : currentHouseTypes.firstOrNull?.typeName);
        final typeChanged =
            existingUnit != null && picked != null && picked != ownType;
        final shownDues = existingUnit != null && !typeChanged
            ? existingUnit.monthlyDues
            : tariffFor(shownHouseType)?.duesAmount;

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            if (!isDirty()) {
              Navigator.pop(ctx);
              return;
            }
            final discard = await AppFullscreenPage.pushConfirmation(
              context: ctx,
              title: 'Kaydedilmemiş değişiklikler',
              message: 'Girdiğiniz bilgiler henüz kaydedilmedi. Çıkmak istediğinize emin misiniz?',
              confirmLabel: 'Değişiklikleri sil',
              cancelLabel: 'Formda kal',
              confirmId: 'discard_changes_confirm_btn',
              cancelId: 'discard_changes_cancel_btn',
            );
            if (discard == true && ctx.mounted) Navigator.pop(ctx);
          },
          child: AppFullscreenPage(
            title: initialUnit != null
                ? 'Kat Maliki & Sakin Tanımla'
                : 'Yeni Daire / Sakin Tanımla',
            subtitle: 'Daire Bilgisi, Kat Maliki (Mülk Sahibi), Kullanım Durumu ve Hane Sakinlerini Belirleyin',
            icon: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.accentCyan.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                SpIcons.personAdd,
                color: AppColors.accentCyan,
                size: 20,
              ),
            ),
            bottomBar: AppFullscreenPage.buildBottomBar(
              context: ctx,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.maybePop(ctx),
                  child: const Text(AppStrings.cancel),
                ),
                testId(
                  'module_save_new_resident_btn',
                  FilledButton(
                    key: const Key('module_save_new_resident_btn'),
                    onPressed: () async {
                      setDlgState(() => formError = null);
                      final unitText = unitCtrl.text.trim();
                      final unitNo = int.tryParse(unitText);

                      if (ownerRef == null ||
                          unitText.isEmpty ||
                          unitNo == null ||
                          unitNo <= 0) {
                        setDlgState(() {
                          formError = 'Lütfen geçerli bir Daire No giriniz ve Kat Maliki kişisini seçiniz.';
                        });
                        return;
                      }

                      // The flat owner gets a login, so the server needs an e-mail.
                      if (ownerPerson != null &&
                          (ownerPerson!.email ?? '').trim().isEmpty) {
                        setDlgState(() {
                          formError = 'Kat Maliki için e-posta gerekli. "Değiştir" ile kişiyi yeniden seçip e-posta ekleyin.';
                        });
                        return;
                      }

                      final landShareError = validateLandShare(
                        landShareCtrl.text,
                      );
                      if (landShareError != null) {
                        setDlgState(() => formError = landShareError);
                        return;
                      }

                      if (occupancyStatus == 'TENANT_OCCUPIED' &&
                          tenantRef == null) {
                        setDlgState(() {
                          formError = 'Daire kirada seçildiğinde lütfen Kiracı kişisini seçiniz.';
                        });
                        return;
                      }

                      // Check if unit is already registered in controller.homeOwners
                      final cleanBlock = selectedBlock
                          .replaceAll('Blok', '')
                          .trim();
                      final existingHo = controller.homeOwners
                          .cast<HomeOwnerItem?>()
                          .firstWhere((h) {
                            if (h == null) return false;
                            return h.unitNo == unitNo &&
                                normalizeBlock(h.block) ==
                                    normalizeBlock(cleanBlock);
                          }, orElse: () => null);

                      final hasExistingPerson =
                          existingHo != null &&
                          (existingHo.ownerFullName.trim().isNotEmpty ||
                              existingHo.isTenantOccupied ||
                              existingHo.isOwnerOccupied);
                      if (hasExistingPerson) {
                        final existingName =
                            existingHo.tenantFullName ??
                            existingHo.ownerFullName;
                        final confirmed = await AppFullscreenPage.pushConfirmation(
                          context: ctx,
                          title: 'Yeni Daire / Sakin Atama Onayı',
                          message:
                              '$selectedBlock Daire $unitNo için halihazırda kayıtlı sakin: "$existingName".\n\n'
                              'Yeni kayıt yapıldığında mevcut sakin geçmiş ikamet arşivine aktarılacak ve yeni sakin aktif yapılacaktır.\n\n'
                              'Bu işlemi onaylıyor musunuz?',
                          confirmLabel: 'Evet, Yeni Sakin Kaydet',
                          cancelLabel: AppStrings.cancel,
                          confirmColor: AppColors.accentCyan,
                          icon: Icons.swap_horiz_rounded,
                          iconColor: AppColors.accentCyan,
                        );
                        if (confirmed != true) return;
                      }

                      if (!ctx.mounted) return;

                      if (typeChanged) {
                        final newTariff = tariffFor(picked);
                        final confirmed = await AppFullscreenPage.pushConfirmation(
                          context: ctx,
                          title: 'Konut Tipi Değişikliği',
                          message:
                              '$selectedBlock Daire $unitNo şu anda ${ownType == null ? 'konut tipsiz' : '"$ownType" tipinde'} (aylık ${formatTry(existingUnit.monthlyDues)}).\n\n'
                              'Konut tipi "$picked"${newTariff == null ? '' : ' (tarife ${formatTry(newTariff.duesAmount)}/ay)'} olarak değiştirilecek. Daireye özel bir aidat tanımlıysa o tutar geçerli kalır.',
                          confirmLabel: 'Evet, Tipi Değiştir',
                          cancelLabel: AppStrings.cancel,
                          confirmColor: AppColors.accentCyan,
                          icon: Icons.home_work_outlined,
                          iconColor: AppColors.accentCyan,
                          confirmId: 'change_house_type_confirm_btn',
                          cancelId: 'change_house_type_cancel_btn',
                        );
                        if (confirmed != true) return;
                      }

                      if (!ctx.mounted) return;

                      final isResident = occupancyStatus == 'OWNER_OCCUPIED';
                      final isTenantOccupied =
                          occupancyStatus == 'TENANT_OCCUPIED';

                      final members = pendingResidents
                          .where((r) => r.person != null)
                          .map(
                            (r) => RegistrationMember(
                              person: r.person!,
                              relationship: r.relationship,
                              fullName: r.summary?.fullName ?? '',
                              phone: r.summary?.phone ?? '',
                              email: r.summary?.email ?? '',
                            ),
                          )
                          .toList();
                      await controller.registerHomeOwner(
                        block: selectedBlock,
                        unitNo: unitNo,
                        ownerRef: ownerRef,
                        ownerName: ownerPerson?.fullName ?? '',
                        phone: ownerPerson?.phone ?? '',
                        email: ownerPerson?.email ?? '',
                        tenantRef: isTenantOccupied ? tenantRef : null,
                        tenantFullName: isTenantOccupied
                            ? tenantPerson?.fullName
                            : null,
                        tenantPhone: isTenantOccupied
                            ? tenantPerson?.phone
                            : null,
                        tenantEmail: isTenantOccupied
                            ? tenantPerson?.email
                            : null,
                        members: members,
                        // Omitted for an existing flat unless it was changed, so the
                        // server keeps the flat's type, tariff and override.
                        houseType: existingUnit == null
                            ? shownHouseType
                            : (typeChanged ? picked : null),
                        duesAmount: null,
                        isResident: isResident,
                        role: isTenantOccupied ? 'TENANT' : 'OWNER',
                        landShare: parseLandShare(landShareCtrl.text),
                      );

                      // The dialog stays open until the server has answered; a refusal is shown here.
                      final registrationError = controller.lastHomeOwnerError;
                      if (registrationError != null) {
                        if (ctx.mounted)
                          setDlgState(() => formError = registrationError);
                        return;
                      }
                      final savedMatch = controller.homeOwners.where(
                        (h) =>
                            normalizeBlock(h.block) ==
                                normalizeBlock(selectedBlock) &&
                            h.unitNo == unitNo,
                      );
                      final resultUnitId =
                          initialUnit?.unitId ??
                          (savedMatch.isNotEmpty
                              ? savedMatch.first.unitId
                              : '');
                      if (ctx.mounted) Navigator.pop(ctx, resultUnitId);

                      if (context.mounted) {
                        final addedCoResidentsCount = members.length;
                        final coResidentMsg = addedCoResidentsCount > 0
                            ? ' ve $addedCoResidentsCount hane sakini'
                            : '';
                        SpToast.success(
                          context,
                          existingUnit == null
                              ? 'Yeni daire ($selectedBlock Daire $unitNo)$coResidentMsg başarıyla eklendi.'
                              : '$selectedBlock Daire $unitNo için sakin kaydı$coResidentMsg başarıyla tamamlandı.',
                        );
                      }
                    },
                    child: const Text(AppStrings.save),
                  ),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (formError != null) ...[
                    // U11: a refused registration is announced, not only coloured red.
                    Semantics(
                      liveRegion: true,
                      label: 'Hata: ${formError!}',
                      child: ExcludeSemantics(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Colors.redAccent.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: AppColors.accentRed,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  formError!,
                                  style: TextStyle(
                                    color: AppColors.dangerText(context),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],

                  // 1. Daire (Bağımsız Bölüm) Bilgisi Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.card(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border(context)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.apartment,
                              size: 16,
                              color: AppColors.accentCyan,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '1. Daire (Bağımsız Bölüm) Bilgisi',
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (shownDues != null) ...[
                              const SizedBox(width: 6),
                              Text(
                                '${formatTry(shownDues)}/ay',
                                style: TextStyle(
                                  color: AppColors.successText(context),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              flex: 5,
                              child: testId(
                                'module_new_resident_block',
                                DropdownButtonFormField<String>(
                                  isExpanded: true,
                                  key: const Key('module_new_resident_block'),
                                  value: selectedBlock,
                                  dropdownColor: AppColors.card(context),
                                  isDense: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Blok Seçiniz',
                                    filled: true,
                                    border: OutlineInputBorder(),
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                  ),
                                  items: currentBlocks
                                      .map(
                                        (b) => DropdownMenuItem(
                                          value: b,
                                          child: Text(b),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: initialUnit != null
                                      ? null
                                      : (val) {
                                          if (val != null)
                                            setDlgState(
                                              () => selectedBlock = val,
                                            );
                                        },
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 4,
                              child: testId(
                                'module_new_resident_unit',
                                TextFormField(
                                  textInputAction: TextInputAction.next,
                                  key: const Key('module_new_resident_unit'),
                                  controller: unitCtrl,
                                  enabled: initialUnit == null,
                                  onChanged: (_) => setDlgState(() {}),
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Daire No *',
                                    hintText: 'Örn: 14',
                                    filled: true,
                                    border: OutlineInputBorder(),
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (currentHouseTypes.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          testId(
                            'module_new_resident_house_type',
                            DropdownButtonFormField<String>(
                              isExpanded: true,
                              key: const Key('module_new_resident_house_type'),
                              value: shownHouseType,
                              isDense: true,
                              dropdownColor: AppColors.card(context),
                              decoration: const InputDecoration(
                                labelText: 'Konut Tipi & Tarife',
                                hintText: 'Konut tipi atanmamış',
                                filled: true,
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                              ),
                              items: [
                                // The flat's type may no longer be defined.
                                if (ownType != null &&
                                    tariffFor(ownType) == null)
                                  DropdownMenuItem<String>(
                                    value: ownType,
                                    child: Text(ownType),
                                  ),
                                for (final ht in currentHouseTypes)
                                  DropdownMenuItem<String>(
                                    value: ht.typeName,
                                    child: Text(
                                      '${ht.typeName} (${formatTry(ht.duesAmount)}/ay)',
                                    ),
                                  ),
                              ],
                              onChanged: (val) {
                                if (val != null) {
                                  setDlgState(() {
                                    pickedHouseType = val;
                                    pickedForUnitId = existingUnit?.unitId;
                                  });
                                }
                              },
                            ),
                          ),
                        ] else ...[
                          const SizedBox(height: 10),
                          SpGuidanceCard(
                            icon: Icons.home_work_outlined,
                            title: 'Konut tipi tanımlanmamış',
                            message: 'Eklemek veya düzenlemek için Konut Tipleri & Tarifeler ekranını açın.',
                            tone: SpTone.warning,
                            action: testId(
                              'module_add_house_type',
                              TextButton.icon(
                                key: const Key('module_add_house_type'),
                                onPressed: () async {
                                  await showManageHouseTypesFullscreen(
                                    context,
                                    controller,
                                  );
                                  if (!context.mounted) return;
                                  setDlgState(() {});
                                },
                                icon: const Icon(Icons.add),
                                label: const Text('Konut Tipleri & Tarifeler'),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // 2. Kat Maliki (Mülk Sahibi) Bilgileri Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.card(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border(context)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              SpIcons.accessKey,
                              size: 16,
                              color: AppColors.accentCyan,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '2. Kat Maliki (Mülk Sahibi) Bilgileri',
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.accentCyan.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.accentCyan.withValues(
                                alpha: 0.25,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                SpIcons.info,
                                size: 15,
                                color: AppColors.accentCyan,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Kat Maliki: Dairenin yasal tapu sahibidir. Demirbaş ve ana bina giderlerinin kanuni muhatabıdır.',
                                  style: TextStyle(
                                    color: AppColors.textPrimary(context),
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        SpPersonField(
                          repository: personRepository,
                          roleContext: 'owner',
                          value: ownerRef,
                          onResolved: (person) => ownerPerson = person,
                          onChanged: (value) =>
                              setDlgState(() => ownerRef = value),
                          id: 'module_new_resident_name',
                          requireEmail: true,
                        ),
                        const SizedBox(height: 10),
                        testId(
                          'module_new_resident_land_share',
                          TextFormField(
                            textInputAction: TextInputAction.next,
                            key: const Key('module_new_resident_land_share'),
                            controller: landShareCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Arsa Payı (pay sayısı)',
                              hintText: 'Örn: 24',
                              helperText: landShareHelp(
                                existingUnit,
                                controller.homeOwners,
                              ),
                              helperMaxLines: 4,
                              filled: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 3. Dairenin Kullanım Durumu Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.card(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.accentGreen.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.sync_alt_rounded,
                              size: 16,
                              color: AppColors.accentGreen,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '3. Dairenin Kullanım Durumu',
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Dairede kat maliki mi oturuyor, kiracı mı var yoksa daire boş mu?',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: testId(
                            'module_occupancy_status_selector',
                            SegmentedButton<String>(
                              // Stacked on phones so no label breaks mid-word.
                              direction: MediaQuery.sizeOf(ctx).width < AppBreakpoints.phone
                                  ? Axis.vertical
                                  : Axis.horizontal,
                              key: const Key(
                                'module_occupancy_status_selector',
                              ),
                              segments: const [
                                ButtonSegment<String>(
                                  value: 'OWNER_OCCUPIED',
                                  label: Text('Malik Oturuyor'),
                                  icon: Icon(Icons.person, size: 16),
                                ),
                                ButtonSegment<String>(
                                  value: 'TENANT_OCCUPIED',
                                  label: Text('Daire Kirada'),
                                  icon: Icon(SpIcons.accessKey, size: 16),
                                ),
                                ButtonSegment<String>(
                                  value: 'VACANT',
                                  label: Text('Boş Daire'),
                                  icon: Icon(
                                    Icons.meeting_room_outlined,
                                    size: 16,
                                  ),
                                ),
                              ],
                              selected: {occupancyStatus},
                              onSelectionChanged: (newSel) {
                                setDlgState(
                                  () => occupancyStatus = newSel.first,
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        if (occupancyStatus == 'OWNER_OCCUPIED') ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accentGreen.withValues(
                                alpha: 0.12,
                              ),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.accentGreen.withValues(
                                  alpha: 0.35,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.check_circle_outline,
                                  size: 15,
                                  color: AppColors.accentGreen,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Malik Oturuyor: Kat maliki bu dairede bizzat ikamet etmektedir. İşletme ve demirbaş aidatlarının doğrudan muhatabıdır. Ayrıca kiracı tanımlanamaz.',
                                    style: TextStyle(
                                      color: AppColors.successText(context),
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else if (occupancyStatus == 'TENANT_OCCUPIED') ...[
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.surface(context),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.accentGreen.withValues(
                                  alpha: 0.25,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(
                                      SpIcons.accessKey,
                                      size: 15,
                                      color: AppColors.accentGreen,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Kiracı Bilgileri (Fiilen İkamet Eden Sakin)',
                                      style: TextStyle(
                                        color: AppColors.textPrimary(context),
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Aylık işletme aidatları kiracıya, demirbaş aidatları kat malikine yansıtılır.',
                                  style: TextStyle(
                                    color: AppColors.textSecondary(context),
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                SpPersonField(
                                  repository: personRepository,
                                  roleContext: 'tenant',
                                  value: tenantRef,
                                  onResolved: (person) => tenantPerson = person,
                                  onChanged: (value) =>
                                      setDlgState(() => tenantRef = value),
                                  id: 'module_new_tenant_name',
                                ),
                              ],
                            ),
                          ),
                        ] else if (occupancyStatus == 'VACANT') ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accentOrange.withValues(
                                alpha: 0.1,
                              ),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.accentOrange.withValues(
                                  alpha: 0.3,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  SpIcons.info,
                                  size: 15,
                                  color: AppColors.accentOrange,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Boş Daire: Dairede şu anda ikamet eden yoktur. Daire boş statüsünde kaydedilir ve tüm aidat borçları kat malikine yansıtılır.',
                                    style: TextStyle(
                                      color: AppColors.textPrimary(context),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Dynamic Household Co-Residents Section (Hane Sakinleri / Birlikte İkamet Eden Bireyler)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.card(context),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.accentCyan.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.family_restroom,
                              size: 16,
                              color: AppColors.accentCyan,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '4. Hane Sakinleri (Birlikte İkamet Eden Bireyler)',
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: testId(
                              'module_add_co_resident_btn',
                              OutlinedButton.icon(
                                key: const Key('module_add_co_resident_btn'),
                                icon: const Icon(
                                  SpIcons.personAdd,
                                  size: 14,
                                  color: AppColors.accentCyan,
                                ),
                                label: Text(
                                  '+ Hane Sakini Ekle',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primaryText(context),
                                  ),
                                ),
                                onPressed: () {
                                  setDlgState(() {
                                    pendingResidents.add(
                                      _PendingResidentEntry(),
                                    );
                                  });
                                },
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  minimumSize: const Size(0, 28),
                                  side: const BorderSide(
                                    color: AppColors.accentCyan,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Dairede birlikte ikamet eden diğer aile bireylerini (eş, çocuk, anne/baba vb.) ekleyebilirsiniz.',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (pendingResidents.isEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 12,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface(context),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.border(context)
                                    .withValues(alpha: 0.5),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  SpIcons.info,
                                  size: 16,
                                  color: AppColors.textSecondary(context),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Henüz eklenen hane sakini yok. Birlikte ikamet eden birey eklemek için "+ Hane Sakini Ekle" butonuna tıklayınız.',
                                    style: TextStyle(
                                      color: AppColors.textSecondary(context),
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          ...pendingResidents.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final res = entry.value;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.surface(context),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: AppColors.accentCyan.withValues(
                                    alpha: 0.35,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.accentCyan
                                              .withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          'Hane Sakini #${idx + 1}',
                                          style: TextStyle(
                                            color: AppColors.primaryText(
                                              context,
                                            ),
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      const Spacer(),
                                      IconButton(
                                        icon: const Icon(
                                          SpIcons.delete,
                                          size: 18,
                                          color: AppColors.accentRed,
                                        ),
                                        tooltip: 'Hane Sakinini Kaldır',
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        onPressed: () {
                                          setDlgState(() {
                                            pendingResidents.removeAt(idx);
                                          });
                                        },
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  SpPersonField(
                                    repository: personRepository,
                                    roleContext: 'household',
                                    value: res.person,
                                    onResolved: (person) =>
                                        res.summary = person,
                                    onChanged: (value) =>
                                        setDlgState(() => res.person = value),
                                    id: 'module_new_member_person_$idx',
                                  ),
                                  const SizedBox(height: 8),
                                  DropdownButtonFormField<String>(
                                    isExpanded: true,
                                    value: HouseholdRelationship.fromValue(
                                      res.relationship,
                                    ).code,
                                    isDense: true,
                                    dropdownColor: AppColors.card(context),
                                    style: TextStyle(
                                      color: AppColors.textPrimary(context),
                                      fontSize: 12,
                                    ),
                                    decoration: InputDecoration(
                                      labelText: 'Yakınlık',
                                      labelStyle: TextStyle(
                                        color: AppColors.textSecondary(context),
                                        fontSize: 12,
                                      ),
                                      filled: true,
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 8,
                                          ),
                                      border: const OutlineInputBorder(),
                                    ),
                                    items: householdRelationshipItems(),
                                    onChanged: (val) {
                                      if (val != null)
                                        setDlgState(
                                          () => res.relationship = val,
                                        );
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                      ],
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
  return savedUnitId;
}

class _PendingResidentEntry {
  PersonRef? person;
  PersonSummary? summary;
  String relationship = 'SPOUSE';
}
