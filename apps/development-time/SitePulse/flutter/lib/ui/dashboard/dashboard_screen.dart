import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_page_header.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import '../payments/finance_hub_page.dart';
import '../../testing/test_id.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import '../components/year_close/fiscal_year_page.dart';
import '../components/management/management_terms_card.dart';
import '../components/accountant/accountant_board_view.dart';
import '../components/app_fullscreen_page.dart';
import '../components/dues/auditor_closed_periods.dart';
import '../components/dues_management_view.dart';
import '../components/manager_cockpit_view.dart';
import '../components/profile_role_sheet.dart';
import '../components/saas_admin_view.dart';
import '../components/unit_matching_criteria_card.dart';
import '../components/virtual_iban_card.dart';
import '../components/house_types_modal.dart';
import '../residents/owners_residents_module_page.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'dashboard_controller.dart';

import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'dialogs/community_dialogs.dart';
import 'dialogs/provisioning_dialogs.dart';
import 'dialogs/add_site_dialog.dart';
import 'dialogs/site_admin_dialogs.dart';
import 'views/home_owners_management_view.dart';
import 'views/resident_home_view.dart';
import 'views/unit_household_card.dart';

class DashboardScreen extends StatefulWidget {
  final DashboardController controller;

  /// Tab shown when the screen is driven by the app router (URL per tab).
  /// When null the screen keeps its own tab state (widget tests, embedding).
  final int? selectedTab;
  final ValueChanged<int>? onTabSelected;

  const DashboardScreen({
    super.key,
    required this.controller,
    this.selectedTab,
    this.onTabSelected,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _localTabIndex = 0;
  Object? _lastSessionShape;

  int get _selectedTabIndex => widget.selectedTab ?? _localTabIndex;

  void _selectTab(int index) {
    if (index != 2 && _focusedResidentUnitId != null) {
      setState(() => _focusedResidentUnitId = null);
    }
    if (widget.onTabSelected != null) {
      widget.onTabSelected!(index);
    } else {
      setState(() => _localTabIndex = index);
    }
  }

  void _openResidentsFromDues({String? unitId}) {
    setState(() => _focusedResidentUnitId = unitId);
    _selectTab(2);
  }

  final ResidentDirectoryFilters _directoryFilters = ResidentDirectoryFilters();
  String? _focusedResidentUnitId;

  @override
  void initState() {
    super.initState();
    RepositoryRegistry.registerSessionRefresh(widget.controller.refreshSession);
    widget.controller.addListener(_onControllerUpdate);
    if (widget.controller.userRole == UserRole.saasAdmin) {
      widget.controller.fetchSaasSites();
    } else {
      widget.controller.fetchResidentDashboard();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (widget.controller.userRole == UserRole.saasAdmin) {
          widget.controller.fetchSaasSites();
        } else {
          widget.controller.fetchHomeOwners();
        }
      }
    });
  }

  @override
  void dispose() {
    RepositoryRegistry.registerSessionRefresh(null);
    _directoryFilters.dispose();
    widget.controller.removeListener(_onControllerUpdate);
    super.dispose();
  }

  void _onControllerUpdate() {
    if (!mounted) return;
    // Changing the manager path changes the tab set; go back to Home explicitly
    // instead of keeping an index that now means a different tab.
    final shape = (widget.controller.userRole, widget.controller.siteAdminPath);
    if (_lastSessionShape != null && _lastSessionShape != shape && widget.onTabSelected == null) {
      _localTabIndex = 0;
    }
    _lastSessionShape = shape;
    setState(() {});

    // Check for auth message
    if (widget.controller.authMessage != null) {
      final message = widget.controller.authMessage!;
      SpToast.show(context, message, inferToastKind(message));
      widget.controller.clearAuthMessage();
    }

    // Check for approval success info
    if (widget.controller.approvalSuccessInfo != null) {
      final info = widget.controller.approvalSuccessInfo!;
      widget.controller.clearApprovalSuccess();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showApprovalSuccessDialog(context, info);
      });
    }

    // Check for provisioned SaaS site credentials
    if (widget.controller.provisionedCredentials != null) {
      final creds = widget.controller.provisionedCredentials!;
      widget.controller.clearProvisionedCredentials();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showSiteProvisionedDialog(context, widget.controller, creds);
      });
    }

    // Check for provisioned Home Owner credentials
    if (widget.controller.provisionedHomeOwner != null) {
      final homeOwner = widget.controller.provisionedHomeOwner!;
      widget.controller.clearProvisionedHomeOwner();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showHomeOwnerProvisionedDialog(context, homeOwner);
      });
    }

    // Check for unit invite info
    if (widget.controller.unitInviteInfo != null) {
      final invite = widget.controller.unitInviteInfo!;
      widget.controller.clearUnitInviteInfo();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showInviteDialog(context, invite);
      });
    }
  }

  /// Whether the session retains manager access.
  bool get _hasManagerAccess =>
      widget.controller.userSession.hasPermission('SITE_MANAGE') ||
      widget.controller.userSession.hasPermission('FINANCE_READ');

  /// Navigation destinations for the current role. Profile is not a tab: it
  /// lives behind the avatar in the app bar.
  List<_NavDestination> _destinations(bool isHomeRole) {
    final session = widget.controller.userSession;
    final isManagerCockpit = widget.controller.userRole == UserRole.siteManager &&
        _hasManagerAccess &&
        widget.controller.siteAdminPath == SiteAdminActivePath.managerCockpit;
    final unmatched = widget.controller.unmatchedBankCount;
    return [
      const _NavDestination(
        id: 'nav_home',
        icon: Icons.home_outlined,
        activeIcon: Icons.home_rounded,
        label: 'Ana Sayfa',
      ),
      if (isManagerCockpit && session.hasPermission('LEDGER_MANAGE_ALL'))
        _NavDestination(
          id: 'nav_dues',
          icon: Icons.payments_outlined,
          activeIcon: Icons.payments_rounded,
          label: 'Aidat Yönetimi',
          badgeCount: unmatched,
          badgeSemantics: unmatched > 0 ? '$unmatched eşleşmemiş banka hareketi' : null,
        ),
      if (session.role != UserRole.accountant &&
          session.role != UserRole.auditor &&
          (session.role != UserRole.siteManager ||
              !isManagerCockpit ||
              session.hasPermission('SITE_MANAGE') ||
              session.hasPermission('PERSON_READ')))
        _NavDestination(
          id: isHomeRole || !isManagerCockpit && session.role == UserRole.siteManager
              ? 'nav_my_flat'
              : (session.role == UserRole.saasAdmin ? 'nav_sites' : 'nav_residents'),
          icon: isHomeRole || session.role == UserRole.siteManager && !isManagerCockpit
              ? Icons.door_front_door_outlined
              : (session.role == UserRole.siteManager ? Icons.group_outlined : Icons.domain_outlined),
          activeIcon: isHomeRole || session.role == UserRole.siteManager && !isManagerCockpit
              ? Icons.door_front_door_rounded
              : (session.role == UserRole.siteManager ? Icons.group_rounded : Icons.domain_rounded),
          label: isHomeRole || session.role == UserRole.siteManager && !isManagerCockpit
              ? 'Dairem'
              : (session.role == UserRole.saasAdmin ? 'Siteler' : 'Sakinler & Malikler'),
        ),
      // Last, so the existing tab indexes stay stable.
      if (isManagerCockpit && session.hasPermission('LEDGER_MANAGE_ALL'))
        const _NavDestination(
          id: 'nav_finance',
          icon: Icons.account_balance_outlined,
          activeIcon: Icons.account_balance,
          label: 'Finans Masası',
        ),
    ];
  }

  Widget _navIcon(_NavDestination d, {required bool active}) {
    final icon = Icon(active ? d.activeIcon : d.icon);
    final withBadge = d.badgeCount > 0
        ? Badge(
            label: Text('${d.badgeCount}'),
            backgroundColor: AppColors.warningFill,
            textColor: AppColors.onFill,
            child: icon,
          )
        : icon;
    // A bar shows either the active or the inactive icon, so each tab has one id node.
    return testId(d.id, withBadge);
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final session = widget.controller.userSession;
    final initial = session.fullName.trim().isEmpty ? '?' : session.fullName.trim().substring(0, 1).toUpperCase();
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final logo = Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: AppColors.accentCyan.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(Icons.domain_rounded, color: AppColors.accentCyan, size: 20),
    );
    return AppBar(
      titleSpacing: AppSpacing.lg,
      title: Row(
        children: [
          if (largeText && session.role == UserRole.siteManager && session.siteName.isNotEmpty)
            Tooltip(
              message: session.siteName,
              child: Semantics(
                label: 'SitePulse. ${session.siteName}',
                child: logo,
              ),
            )
          else
            ExcludeSemantics(child: logo),
          if (!largeText) ...[
            const SizedBox(width: AppSpacing.sm),
            Text(
              'SitePulse',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 18,
                letterSpacing: -0.5,
                color: AppColors.textPrimary(context),
              ),
            ),
          ],
          const SizedBox(width: AppSpacing.sm),
          if (session.role != UserRole.siteManager || _hasManagerAccess)
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                  border: Border.all(color: AppColors.border(context)),
                ),
                child: Text(
                  session.role.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary(context), fontWeight: FontWeight.w500),
                ),
              ),
            ),
          if (!largeText && session.role == UserRole.siteManager && session.siteName.isNotEmpty) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Tooltip(
                message: session.siteName,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.accentCyan.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadius.chip),
                    border: Border.all(color: AppColors.accentCyan.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const ExcludeSemantics(child: Icon(Icons.apartment, size: 14, color: AppColors.accentCyan)),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          session.siteName,
                          style: TextStyle(fontSize: 12, color: AppColors.primaryText(context), fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: AppSpacing.sm),
          child: testId('btn_open_profile', IconButton(
            tooltip: 'Profil, tema ve çıkış',
            onPressed: () => _openProfileSheet(context),
            icon: CircleAvatar(
              radius: 16,
              backgroundColor: AppColors.primaryFill,
              child: Text(
                initial,
                style: const TextStyle(color: AppColors.onFill, fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
          )),
        ),
      ],
    );
  }

  /// Page-level offline state (inline banner, not a snackbar).
  Widget _buildOfflineBanner() {
    return testId('offline_banner', Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.accentOrange.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: AppColors.accentOrange.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, color: AppColors.warningText(context), size: 20),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                'Çevrimdışısınız. Gösterilen bilgiler son eşitlemeden (${widget.controller.lastSyncTime}); '
                'bağlantı gelince yenilenecek.',
                style: TextStyle(fontSize: 14, color: AppColors.textPrimary(context)),
              ),
            ),
          ],
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.controller.userSession;
    final isHomeRole = session.role == UserRole.homeOwner || session.role == UserRole.homeResident;
    final destinations = _destinations(isHomeRole);
    final safeIndex = _selectedTabIndex < 0 || _selectedTabIndex >= destinations.length ? 0 : _selectedTabIndex;
    final wide = MediaQuery.sizeOf(context).width >= AppBreakpoints.expanded;

    final content = RefreshIndicator(
      onRefresh: () async {
        if (widget.controller.userRole == UserRole.saasAdmin) {
          await widget.controller.fetchSaasSites();
        } else {
          await widget.controller.fetchResidentDashboard();
          await widget.controller.fetchHomeOwners();
        }
      },
      color: AppColors.accentCyan,
      child: SingleChildScrollView(
        // Resets scroll position per tab; not an automation target. testid-lint: ignore
        key: ValueKey('tab_scroll_$safeIndex'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(
          horizontal: wide ? AppSpacing.xl : AppSpacing.screenGutter,
          vertical: AppSpacing.md,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: AppBreakpoints.maxContentWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.controller.isOffline) _buildOfflineBanner(),
                if (widget.controller.userRole == UserRole.siteManager && _hasManagerAccess)
                  _buildSiteManagerPathSwitcher(),
                _buildCurrentTabContent(isHomeRole, safeIndex),
              ],
            ),
          ),
        ),
      ),
    );

    return Scaffold(
      appBar: _buildAppBar(context),
      body: SafeArea(
        child: wide && destinations.length > 1
            ? Row(
                children: [
                  NavigationRail(
                    selectedIndex: safeIndex,
                    onDestinationSelected: _selectTab,
                    labelType: NavigationRailLabelType.all,
                    minWidth: 88,
                    indicatorColor: AppColors.accentCyan.withValues(alpha: 0.18),
                    destinations: [
                      for (final d in destinations)
                        NavigationRailDestination(
                          icon: _navIcon(d, active: false),
                          selectedIcon: _navIcon(d, active: true),
                          label: Text(d.label),
                        ),
                    ],
                  ),
                  VerticalDivider(width: 1, thickness: 1, color: AppColors.border(context)),
                  Expanded(child: content),
                ],
              )
            : content,
      ),
      bottomNavigationBar: wide || destinations.length < 2
          ? null
          : Container(
              decoration: BoxDecoration(
                color: AppColors.surface(context),
                border: Border(top: BorderSide(color: AppColors.border(context), width: 1)),
              ),
              child: BottomNavigationBar(
                currentIndex: safeIndex,
                onTap: _selectTab,
                backgroundColor: Colors.transparent,
                selectedItemColor: AppColors.isDark(context) ? AppColors.primaryTextDark : AppColors.lightTextPrimary,
                unselectedItemColor: AppColors.textSecondary(context),
                selectedFontSize: 12,
                unselectedFontSize: 12,
                selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600),
                type: BottomNavigationBarType.fixed,
                elevation: 0,
                items: [
                  for (final d in destinations)
                    BottomNavigationBarItem(
                      icon: _navIcon(d, active: false),
                      activeIcon: _navIcon(d, active: true),
                      label: d.label,
                      tooltip: d.badgeSemantics ?? d.label,
                    ),
                ],
              ),
            ),
    );
  }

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
                child: testId('role_path_manager_cockpit', _PathSegment(
                  selected: currentPath == SiteAdminActivePath.managerCockpit,
                  icon: Icons.apartment_rounded,
                  label: '$siteName Yönetimi',
                  semanticsLabel: 'Site yönetimi: $siteName',
                  onTap: () => widget.controller.setSiteAdminPath(SiteAdminActivePath.managerCockpit),
                )),
              ),
              Expanded(
                child: testId('role_path_my_flat', _PathSegment(
                  selected: currentPath == SiteAdminActivePath.myFlatOwner,
                  icon: Icons.door_front_door_rounded,
                  label: 'Kendi Dairem',
                  semanticsLabel: 'Kendi dairem, kat maliki görünümü',
                  onTap: () => widget.controller.setSiteAdminPath(SiteAdminActivePath.myFlatOwner),
                )),
              ),
              testId('role_path_explanation', const Tooltip(
                message: 'Yalnızca ekran görünümünü değiştirir; aktif yetkileriniz aynı kalır.',
                child: Padding(padding: EdgeInsets.all(AppSpacing.xs), child: Icon(SpIcons.info, size: 18)),
              )),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentTabContent(bool isHomeRole, int selectedTabIndex) {
    final isManagerCockpit = widget.controller.userRole == UserRole.siteManager &&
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
        return const FinanceHubView();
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
        if (!_hasManagerAccess || currentPath == SiteAdminActivePath.myFlatOwner) {
          // A manager viewing their own flat sees exactly the owner's home.
          return ResidentHomeView(controller: widget.controller, isOwner: true);
        } else if (!widget.controller.userSession.hasPermission('SITE_MANAGE')) {
          return const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ManagementTermsCard(),
            ],
          );
        } else {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ManagerCockpitView(
                controller: widget.controller,
                onAddResidentTap: _openAddResident,
                onInviteResidentsTap: widget.controller.generateSiteInviteLink,
                onCreateAnnouncementTap: () => showCreateAnnouncementPage(context, widget.controller),
                onManageHouseTypesTap: _showManageHouseTypesDialog,
                onManageHomeOwnersTap: () => _selectTab(2),
                onNavigateToDuesTab: () => _selectTab(1),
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
              icon: Icons.account_balance_outlined,
              actions: [FiscalYearPage.entryButton(context, role: UserRole.auditor)],
            ),
            const SizedBox(height: AppSpacing.lg),
            const ManagementTermsCard(),
            const AuditorClosedPeriods(),
            const SizedBox(height: AppSpacing.lg),
            const FinanceHubView(readOnly: true),
          ],
        );
      case UserRole.saasAdmin:
        return SaasAdminView(
          controller: widget.controller,
          onAddSiteTap: () => showAddSiteDialog(context, widget.controller),
          onEditSiteTap: (site) => showEditSiteDialog(context, widget.controller, site),
          onDeleteSiteTap: (site) => confirmDeleteSite(context, widget.controller, site),
          onResetPasswordTap: (site) => confirmResetAdminPassword(context, widget.controller, site),
        );
    }
  }

  Widget _buildSecondaryTabContent(bool isHomeRole) {
    if (isHomeRole) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SpPageHeader(title: 'Dairem & Hane Bilgileri', icon: Icons.home_outlined),
          const SizedBox(height: AppSpacing.lg),
          UnitHouseholdCard(controller: widget.controller),
          const SizedBox(height: 16),
          VirtualIbanCard(
            iban: widget.controller.activeUnit.virtualIban ?? 'TR64 0020 5000 0986 3791 6000 14',
            unitDesc: '${unitLabel(widget.controller.activeUnit.block, widget.controller.activeUnit.unitNo)}',
          ),
          const SizedBox(height: 16),
          UnitMatchingCriteriaCard(controller: widget.controller),
        ],
      );
    } else if (widget.controller.userRole == UserRole.siteManager) {
      final currentPath = widget.controller.siteAdminPath;
      if (!_hasManagerAccess || currentPath == SiteAdminActivePath.myFlatOwner) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SpPageHeader(title: 'Dairem & Hane Bilgileri', icon: Icons.home_outlined),
            const SizedBox(height: AppSpacing.lg),
            UnitHouseholdCard(controller: widget.controller),
            const SizedBox(height: 16),
            VirtualIbanCard(
              iban: widget.controller.activeUnit.virtualIban ?? 'TR91 0020 5000 0986 3791 6000 01',
              unitDesc: '${unitLabel(widget.controller.activeUnit.block, widget.controller.activeUnit.unitNo)}',
            ),
            const SizedBox(height: 16),
            UnitMatchingCriteriaCard(controller: widget.controller),
          ],
        );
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
        onAddSiteTap: () => showAddSiteDialog(context, widget.controller),
        onEditSiteTap: (site) => showEditSiteDialog(context, widget.controller, site),
        onDeleteSiteTap: (site) => confirmDeleteSite(context, widget.controller, site),
        onResetPasswordTap: (site) => confirmResetAdminPassword(context, widget.controller, site),
      );
    }
  }

  void _openAddResident() {
    unawaited(
      showAddResidentRegistrationPage(
        context,
        controller: widget.controller,
        personRepository: RepositoryRegistry.person(),
      ),
    );
  }

  void _openProfileSheet(BuildContext context) {
    AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => ProfileRoleSheet(controller: widget.controller),
    );
  }

  Future<void> _showManageHouseTypesDialog() async {
    await showManageHouseTypesFullscreen(context, widget.controller);
  }

}

/// One navigation destination (bottom bar on phones, rail on wide screens).
class _NavDestination {
  final String id;
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int badgeCount;
  final String? badgeSemantics;

  const _NavDestination({
    required this.id,
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.badgeCount = 0,
    this.badgeSemantics,
  });
}

/// One half of the manager's "site management / my flat" switch.
///
/// Announces itself as a selectable button with its selected state, keeps a
/// 48 dp target, and ellipsizes long site names (full name in the tooltip).
class _PathSegment extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;

  const _PathSegment({
    required this.selected,
    required this.icon,
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? AppColors.onFill : AppColors.textSecondary(context);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: semanticsLabel,
      excludeSemantics: true,
      onTap: selected ? null : onTap,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: selected ? null : onTap,
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 150),
            constraints: const BoxConstraints(minHeight: kMinTouchTarget),
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm, horizontal: AppSpacing.sm),
            decoration: BoxDecoration(
              color: selected ? AppColors.primaryFill : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: foreground),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: foreground),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
