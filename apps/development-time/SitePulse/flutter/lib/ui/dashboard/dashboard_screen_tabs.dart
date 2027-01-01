part of 'dashboard_screen.dart';

/// The body shown for each role and navigation tab.
extension _DashboardTabs on _DashboardScreenState {
  Widget _buildSiteManagerPathSwitcher() {
    final currentPath = widget.controller.siteAdminPath;
    final siteName = widget.controller.userSession.siteName;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: testId(
                  'role_path_manager_cockpit',
                  _PathSegment(
                    selected: currentPath == SiteAdminActivePath.managerCockpit,
                    icon: Icons.apartment_rounded,
                    label: '$siteName Yönetimi',
                    semanticsLabel: 'Site yönetimi: $siteName',
                    onTap: () => widget.controller.setSiteAdminPath(
                      SiteAdminActivePath.managerCockpit,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: testId(
                  'role_path_my_flat',
                  _PathSegment(
                    selected: currentPath == SiteAdminActivePath.myFlatOwner,
                    icon: Icons.door_front_door_rounded,
                    label: 'Kendi Dairem',
                    semanticsLabel: 'Kendi dairem, kat maliki görünümü',
                    onTap: () => widget.controller.setSiteAdminPath(
                      SiteAdminActivePath.myFlatOwner,
                    ),
                  ),
                ),
              ),
              testId(
                'role_path_explanation',
                const Tooltip(
                  message: 'Yalnızca ekran görünümünü değiştirir; aktif yetkileriniz aynı kalır.',
                  child: Padding(
                    padding: EdgeInsets.all(AppSpacing.xs),
                    child: Icon(SpIcons.info, size: 18),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentTabContent(bool isHomeRole, int selectedTabIndex) {
    final isManagerCockpit =
        widget.controller.userRole == UserRole.siteManager &&
        _hasManagerAccess &&
        widget.controller.siteAdminPath == SiteAdminActivePath.managerCockpit;

    if (isManagerCockpit) {
      if (selectedTabIndex == 1) {
        return DuesManagementView(
          controller: widget.controller,
          onOpenResidents: _openResidentsFromDues,
        );
      } else if (selectedTabIndex == 2) {
        return _buildSecondaryTabContent(isHomeRole);
      } else if (selectedTabIndex == 3) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            FiscalYearPage.entryButton(context),
            FinanceHubView(
              onOpenResidents: ({unitId}) => openResidentsModuleFullscreen(
                context,
                widget.controller,
                unitId: unitId,
              ),
            ),
          ],
        );
      }
    } else {
      if (selectedTabIndex == 1) {
        return _buildSecondaryTabContent(isHomeRole);
      }
    }

    // Tab 0: Main Screen according to Role
    switch (widget.controller.userRole) {
      case UserRole.homeOwner:
      case UserRole.homeResident:
        return ResidentHomeView(
          controller: widget.controller,
          isOwner: widget.controller.userRole == UserRole.homeOwner,
        );
      case UserRole.siteManager:
        final currentPath = widget.controller.siteAdminPath;
        if (!_hasManagerAccess ||
            currentPath == SiteAdminActivePath.myFlatOwner) {
          // A manager viewing their own flat sees exactly the owner's home.
          return ResidentHomeView(controller: widget.controller, isOwner: true);
        } else if (!widget.controller.userSession.hasPermission(
          'SITE_MANAGE',
        )) {
          return const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [ManagementTermsCard()],
          );
        } else {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ReloadOnReturn(
                onReload: () => widget.controller.residentsController
                    .reloadPendingRegistrations(
                      widget.controller.currentManagedSite?.id,
                    ),
                child: ManagerCockpitView(
                  controller: widget.controller,
                  queueAnchorKey: _managerQueueAnchor,
                  onAddResidentTap: _openAddResident,
                  onInviteResidentsTap:
                      widget.controller.generateSiteInviteLink,
                  onCreateAnnouncementTap: () =>
                      showCreateAnnouncementPage(context, widget.controller),
                  onManageAnnouncementsTap: () =>
                      showManageAnnouncementsPage(context, widget.controller),
                  onManageHouseTypesTap: _showManageHouseTypesDialog,
                  onManageHomeOwnersTap: () => _selectTab(2),
                  onNavigateToDuesTab: () => _selectTab(1),
                ),
              ),
            ],
          );
        }
      case UserRole.accountant:
        return const AccountantBoardView();
      case UserRole.auditor:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SpPageHeader(
              title: 'Finans Masası',
              subtitle: widget.controller.userSession.siteName.isEmpty
                  ? null
                  : widget.controller.userSession.siteName,
              icon: Icons.account_balance_outlined,
            ),
            const SizedBox(height: AppSpacing.md),
            // One navigation row on the same gutter as the sections below.
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FiscalYearPage.entryButton(context, role: UserRole.auditor),
                const ManagementTermsCard(),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            WaitingApprovalsCard(
              siteName: widget.controller.userSession.siteName,
              readOnly: true,
            ),
            // The finance tabs sit above the closed-month list (#2261 UX7-2).
            const FinanceHubView(readOnly: true),
            const SizedBox(height: AppSpacing.lg),
            const AuditorClosedPeriods(),
          ],
        );
      case UserRole.saasAdmin:
        return SaasAdminView(
          controller: widget.controller,
          onAddSiteTap: () => showAddSiteDialog(context, widget.controller),
          onEditSiteTap: (site) =>
              showEditSiteDialog(context, widget.controller, site),
          onDeleteSiteTap: (site) =>
              confirmDeleteSite(context, widget.controller, site),
          onResetPasswordTap: (site) =>
              confirmResetAdminPassword(context, widget.controller, site),
        );
    }
  }

  Widget _buildMyFlatTabContent() {
    final activeUnit = widget.controller.activeUnit;
    if (activeUnit.id.isEmpty || widget.controller.activeUnitIsHistorical) {
      final siteName = widget.controller.userSession.siteName;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SpPageHeader(
            title: 'Dairem & Hane Bilgileri',
            icon: Icons.home_outlined,
            subtitle: siteName.isEmpty ? null : siteName,
          ),
          const SizedBox(height: AppSpacing.lg),
          const NoActiveUnitGuidanceCard(),
          const PastUnitsCard(),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SpPageHeader(
          title: 'Dairem & Hane Bilgileri',
          icon: Icons.home_outlined,
        ),
        const SizedBox(height: AppSpacing.lg),
        UnitHouseholdCard(controller: widget.controller),
        const SizedBox(height: AppSpacing.lg),
        VirtualIbanCard(
          iban: activeUnit.virtualIban ?? '',
          unitDesc: activeUnit.displayLabel,
        ),
        const SizedBox(height: AppSpacing.lg),
        UnitMatchingCriteriaCard(
          controller: widget.controller,
          showVirtualIban: false,
        ),
      ],
    );
  }

  Widget _buildSecondaryTabContent(bool isHomeRole) {
    if (isHomeRole) {
      return _buildMyFlatTabContent();
    } else if (widget.controller.userRole == UserRole.siteManager) {
      final currentPath = widget.controller.siteAdminPath;
      if (!_hasManagerAccess ||
          currentPath == SiteAdminActivePath.myFlatOwner) {
        return _buildMyFlatTabContent();
      } else {
        return HomeOwnersManagementView(
          controller: widget.controller,
          filters: _directoryFilters,
          initialUnitId: _focusedResidentUnitId,
          onManageHouseTypes: _showManageHouseTypesDialog,
        );
      }
    } else {
      return SaasAdminView(
        controller: widget.controller,
        directoryOnly: true,
        onAddSiteTap: () => showAddSiteDialog(context, widget.controller),
        onEditSiteTap: (site) =>
            showEditSiteDialog(context, widget.controller, site),
        onDeleteSiteTap: (site) =>
            confirmDeleteSite(context, widget.controller, site),
        onResetPasswordTap: (site) =>
            confirmResetAdminPassword(context, widget.controller, site),
      );
    }
  }
}
