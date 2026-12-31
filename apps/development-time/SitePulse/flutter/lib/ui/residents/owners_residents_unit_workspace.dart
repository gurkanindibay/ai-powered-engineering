part of 'owners_residents_module_page.dart';

/// Which of the two workspace modes is showing.
enum UnitWorkspaceMode { actions, information }

/// Opens the unit workspace for one unit inside the tab.
extension _UnitWorkspace on _OwnersResidentsModulePageState {
  Future<void> _openUnitWorkspace(
    HomeOwnerItem ho, {
    UnitWorkspaceMode mode = UnitWorkspaceMode.actions,
    FocusNode? returnFocusNode,
  }) async {
    _selectUnit(ho, mode: mode, returnFocusNode: returnFocusNode);
  }

  /// Person card -> unit: opens the workspace of [unitId] from the card's unit rows.
  Future<void> _openUnitById(String unitId) async {
    final matches = widget.controller.homeOwners.where(
      (h) => h.unitId == unitId,
    );
    if (matches.isEmpty) {
      if (mounted) SpToast.info(context, 'Daire bu listede bulunamadı.');
      return;
    }
    final tabRoute = ModalRoute.of(context);
    if (tabRoute != null && mounted) {
      Navigator.of(context).popUntil((r) => r == tabRoute);
    }
    await _openUnitWorkspace(
      matches.first,
      returnFocusNode: _getActionFocusNode(matches.first.unitId),
    );
  }

  Future<UnitBalances?> Function()? get _balanceLoader =>
      widget.controller.userSession.hasPermission('FINANCE_READ')
      ? loadUnitBalances
      : null;

  List<PersonFlat> _flatsOfPerson(int personId) => [
    for (final unit in widget.controller.homeOwners)
      if (unit.ownerPersonId == personId)
        (
          unitId: unit.unitId,
          label: unitLabel(unit.block, unit.unitNo),
          relation: unit.isResident ? 'OCCUPANT_OWNER' : 'OWNER',
        )
      else if (unit.tenantPersonId == personId)
        (
          unitId: unit.unitId,
          label: unitLabel(unit.block, unit.unitNo),
          relation: 'TENANT',
        ),
  ];

  /// Unit -> person card. The card edits reload the unit list, so every open unit
  /// workspace shows the new name at once.
  Future<void> _openPerson(int personId) async {
    await AppFullscreenPage.push<void>(
      context: context,
      builder: (_) => PersonProfilePage(
        personId: personId,
        onOpenUnit: _openUnitById,
        onGiveRole: _giveRole,
        onChanged: _refreshPeople,
        loadBalances: _balanceLoader,
        canManageLogin: widget.controller.userSession.hasPermission(
          'PERSON_MANAGE',
        ),
      ),
    );
  }

  Future<void> _refreshPeople(PersonSummary person) async {
    widget.controller.applyPersonUpdate(
      person.personId,
      fullName: person.fullName,
      phone: person.phone,
      email: person.email,
    );
    await widget.controller.fetchHomeOwners();
  }

  /// Person-first action: the person is fixed, the manager picks the unit, then the
  /// unit workspace offers the role actions legal for that unit.
  Future<void> _giveRole(PersonSummary person, String role) async {
    final units = widget.controller.homeOwners;
    final picked = await showSpSelection<HomeOwnerItem>(
      context: context,
      title: '${person.fullName} için daire seçin',
      options: units,
      labelOf: (h) => h.unitNo > 0
          ? unitLabel(h.block, h.unitNo)
          : '${blockLabel(h.block)} · Daire Atanmadı',
      idOf: (h) => 'person_role_unit_${h.unitId}',
    );
    if (picked == null || !mounted) return;
    final tabRoute = ModalRoute.of(context);
    if (tabRoute != null && mounted) {
      Navigator.of(context).popUntil((r) => r == tabRoute);
    }
    SpToast.info(
      context,
      '${person.fullName}: daire işlemlerinden ${_roleHint(role)} seçin.',
    );
    await _openUnitWorkspace(
      picked,
      returnFocusNode: _getActionFocusNode(picked.unitId),
    );
  }

  String _roleHint(String role) => switch (role) {
    'TENANT' => '"Kiracı yerleştir"i',
    'OWNER' => '"Mülkiyet devri"ni',
    _ => '"Hane üyesi ekle"yi',
  };

  List<_WorkspaceAction> _workspaceActionsFor(HomeOwnerItem ho) {
    final session = widget.controller.userSession;
    final flat = widget.controller.monthFlats
        .where((f) => f.id == ho.unitId)
        .firstOrNull;
    final owes = flat != null && flat.hasOpenDebt;
    final overdue = flat != null && flat.isOverdue;
    return _workspaceActions(
      ho,
      collect: owes && session.hasPermission('PAYMENT_RECORD_MANUAL')
          ? () => openFlatCollection(
              context,
              widget.controller,
              flat,
              widget.controller.fetchSiteManagerOverview,
            )
          : null,
      remind: overdue && session.hasPermission('FINANCE_MANAGE')
          ? () async {
              final sent = await confirmAndSendFlatReminder(context, flat);
              if (sent) await widget.controller.fetchSiteManagerOverview();
            }
          : null,
      registerOwner: (unit) => _openAddResident(context, initialUnit: unit),
      selectContact: _showSelectPrimaryResponsibleDialog,
      addMember: _openAddHouseholdMember,
      editResidents: (unit) => _openEditHomeOwner(unit, initialTab: 0),
      editOwner: (unit) => _openEditHomeOwner(unit, initialTab: 1),
      moveIn: (unit, command) => _openMoveIn(unit, command: command),
      ownerMoveIn: (unit, command) => _openOwnerMoveIn(unit, command: command),
      moveOut: _openMoveOut,
      transfer: _openTransferOwnership,
      history: _openUnitHistory,
      iban: _openIbanDetails,
      statement: (unit) => AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => ResidentStatementPage(
          unitId: unit.unitId,
          subtitle: unitLabel(unit.block, unit.unitNo),
          staffView: const {
            UserRole.siteManager,
            UserRole.accountant,
            UserRole.auditor,
          }.contains(widget.controller.userSession.role),
        ),
      ),
      delete: _openDeleteUnit,
    );
  }
}

/// Actions and information for one unit. Reads the unit from the controller so it follows
/// changes made by the action pages it opens.
class _UnitWorkspacePage extends StatefulWidget {
  final DashboardController controller;
  final String unitId;
  final UnitWorkspaceMode initialMode;
  final List<_WorkspaceAction> Function(HomeOwnerItem ho) actionsFor;
  final Future<void> Function(int personId) onOpenPerson;
  final bool embedded;
  final VoidCallback? onClose;
  final FocusNode? headingFocusNode;

  const _UnitWorkspacePage({
    required this.controller,
    required this.unitId,
    required this.initialMode,
    required this.actionsFor,
    required this.onOpenPerson,
    this.embedded = true,
    this.onClose,
    this.headingFocusNode,
  });

  @override
  State<_UnitWorkspacePage> createState() => _UnitWorkspacePageState();
}

class _UnitWorkspacePageState extends State<_UnitWorkspacePage> {
  late UnitWorkspaceMode _mode = widget.initialMode;

  void _update(VoidCallback change) => setState(change);

  @override
  void didUpdateWidget(covariant _UnitWorkspacePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.unitId != widget.unitId ||
        oldWidget.initialMode != widget.initialMode) {
      _mode = widget.initialMode;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final matches = widget.controller.homeOwners.where(
          (h) => h.unitId == widget.unitId,
        );
        if (matches.isEmpty) {
          final missing = testId(
            'workspace_unit_missing',
            const Text('Daire bulunamadı.', key: Key('workspace_unit_missing')),
          );
          if (!widget.embedded) {
            return AppFullscreenPage(
              title: 'Daire',
              maxWidth: 720,
              bottomBar: _returnBar(context),
              child: missing,
            );
          }
          return _embeddedFrame(
            context,
            title: 'Daire',
            subtitle: null,
            child: missing,
          );
        }
        final ho = matches.first;
        final title = ho.unitNo > 0
            ? unitLabel(ho.block, ho.unitNo)
            : '${ho.block} • Daire Atanmadı';
        final subtitle = 'Kat ${ho.floor} • Arsa Payı: ${ho.landShare}';
        final availableActions = widget.actionsFor(ho);
        final promoteTransfer =
            MediaQuery.sizeOf(context).width < AppBreakpoints.compactCard &&
            _mode == UnitWorkspaceMode.actions;
        final body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (promoteTransfer)
              for (final action in availableActions.where(
                (action) => action.id == 'transfer_ownership',
              ))
                _actionRow(context, ho, action),
            _identity(context, ho),
            const SizedBox(height: 12),
            _modeSwitch(context, ho.unitId),
            const SizedBox(height: 12),
            if (_mode == UnitWorkspaceMode.actions)
              _actionList(context, ho, availableActions, promoteTransfer)
            else
              _information(context, ho),
            if (!widget.embedded) const SizedBox(height: 24),
          ],
        );

        if (!widget.embedded) {
          return AppFullscreenPage(
            title: title,
            subtitle: subtitle,
            icon: const Icon(
              Icons.door_front_door_outlined,
              color: AppColors.accentCyan,
            ),
            maxWidth: 720,
            bottomBar: _returnBar(context),
            child: body,
          );
        }

        return _embeddedFrame(
          context,
          title: title,
          subtitle: subtitle,
          child: body,
        );
      },
    );
  }

  Widget _embeddedFrame(
    BuildContext context, {
    required String title,
    required String? subtitle,
    required Widget child,
  }) {
    final compact = MediaQuery.sizeOf(context).width < 420;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? AppSpacing.md : AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.door_front_door_outlined,
                color: AppColors.accentCyan,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Focus(
                      focusNode: widget.headingFocusNode,
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AppColors.textSecondary(context)),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.onClose != null)
                testId(
                  'workspace_return_btn',
                  OutlinedButton.icon(
                    key: const Key('workspace_return_btn'),
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: Text(compact ? 'Geri' : 'Listeye Dön'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          child,
        ],
      ),
    );
  }

  Widget _returnBar(BuildContext context) => AppFullscreenPage.buildBottomBar(
    context: context,
    children: [
      testId(
        'workspace_return_btn',
        OutlinedButton(
          key: const Key('workspace_return_btn'),
          onPressed: widget.onClose ?? () => Navigator.of(context).maybePop(),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          child: const Text('Listeye Dön'),
        ),
      ),
    ],
  );

  int _cardTab = 0;

  Widget _modeSwitch(BuildContext context, String unitId) {
    Widget tab(UnitWorkspaceMode mode, String id, String label) {
      final selected = _mode == mode;
      return Expanded(
        child: selectableSemantics(
          selected: selected,
          child: testId(
            id,
            InkWell(
              key: Key(id),
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _mode = mode),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.card(context)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: selected
                      ? Border.all(
                          color: AppColors.accentCyan.withValues(alpha: 0.5),
                        )
                      : null,
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: selected
                        ? AppColors.primaryText(context)
                        : AppColors.textSecondary(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.background(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.border(context).withValues(alpha: 0.6),
        ),
      ),
      child: Row(
        children: [
          tab(
            UnitWorkspaceMode.actions,
            'workspace_mode_actions_$unitId',
            'İşlemler',
          ),
          tab(
            UnitWorkspaceMode.information,
            'workspace_mode_info_$unitId',
            'Daire Bilgileri',
          ),
        ],
      ),
    );
  }

  Widget _actionList(
    BuildContext context,
    HomeOwnerItem ho,
    List<_WorkspaceAction> available,
    bool transferPromoted,
  ) {
    // Ownership transfer is a frequent action and should remain easy to find.
    final actions = [
      if (!transferPromoted)
        ...available.where((a) => a.id == 'transfer_ownership'),
      ...available.where((a) => a.id != 'transfer_ownership'),
    ];
    final groups = <String>[];
    for (final a in actions) {
      if (!groups.contains(a.group)) groups.add(a.group);
    }
    return testId(
      'workspace_actions',
      Column(
        key: const Key('workspace_actions'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final group in groups) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 6),
              child: Text(
                group,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            for (final a in actions.where((x) => x.group == group))
              _actionRow(context, ho, a),
          ],
        ],
      ),
    );
  }

  static String? _legacyKeyFor(String actionId, String unitId) {
    switch (actionId) {
      case 'register_owner':
        return 'module_register_owner_$unitId';
      case 'select_contact':
        return 'module_set_responsible_$unitId';
      case 'add_member':
        return 'module_add_resident_to_$unitId';
      case 'tenant_move_in':
        return 'module_move_in_$unitId';
      case 'replace_tenant':
        return 'module_quick_move_in_$unitId';
      case 'owner_move_in':
        return 'module_owner_move_in_$unitId';
      case 'owner_rents_out':
        return 'module_add_tenant_$unitId';
      case 'owner_takes_back':
        return 'module_owner_takes_back_$unitId';
      case 'move_out':
        return 'module_move_out_$unitId';
      case 'transfer_ownership':
        return 'module_transfer_ownership_$unitId';
      case 'history':
        return 'module_history_ho_$unitId';
      case 'iban':
        return 'module_iban_ho_$unitId';
      case 'statement':
        return 'btn_statement_$unitId';
      case 'delete':
        return 'module_delete_ho_$unitId';
      default:
        return null;
    }
  }

  Widget _actionRow(
    BuildContext context,
    HomeOwnerItem ho,
    _WorkspaceAction a,
  ) {
    final id = 'workspace_action_${a.id}_${ho.unitId}';
    final legacyKey = _legacyKeyFor(a.id, ho.unitId);
    final rowWidget = Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: testId(
        id,
        InkWell(
          key: Key(id),
          borderRadius: BorderRadius.circular(12),
          onTap: a.onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 72),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: a.color.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Icon(a.icon, size: 22, color: a.color),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        a.label,
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        a.hint,
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: AppColors.textSecondary(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (legacyKey != null) {
      return KeyedSubtree(key: Key(legacyKey), child: rowWidget);
    }
    return rowWidget;
  }
}
