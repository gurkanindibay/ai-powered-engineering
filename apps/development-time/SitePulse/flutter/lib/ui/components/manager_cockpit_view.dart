import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_page_header.dart';
import 'announcement_actions.dart';
import 'open_issue_reports_card.dart';
import '../residents/approve_registration_button.dart';
import 'waiting_approvals_card.dart';
import '../../testing/test_id.dart';
import 'tr_formats.dart';
import 'package:flutter/material.dart';
import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../dashboard/dashboard_controller.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import '../payments/operating_budget_page.dart';
import '../payments/finance_hub_page.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'app_fullscreen_page.dart';
import 'registration_reject_reason_page.dart';
import 'sp_dialog_pages.dart';
import 'dues/close_month_card.dart';
import 'management/management_terms_card.dart';
import 'dues/dues_period_matrix.dart';
import 'year_close/simple_mode_year_card.dart';
import 'dues/dues_close_wizard.dart';
import 'dues/open_receivable_banner.dart';
import 'registration/pending_registration_warnings.dart';
import 'registration/registration_history_page.dart';
import 'submission_age.dart';
import '../residents/people_directory_page.dart';
import 'setup_steps_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import '../../l10n/app_strings.dart';
import '../design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import '../residents/block_units_create_page.dart';
import '../residents/person_import_page.dart';
import 'manager_setup_checklist.dart';
import 'package:sitepulse/repository_registry.dart';
import 'dues/batch_reminder_runner.dart';
import '../features/payments/views/payment_tracking_page.dart';
import '../features/capital_projects/views/capital_projects_view.dart';

part 'manager_cockpit_pending_request_card.dart';
part 'manager_cockpit_shortcuts.dart';
class ManagerCockpitView extends StatelessWidget {
  final DashboardController controller;
  final VoidCallback onAddResidentTap;
  final VoidCallback? onInviteResidentsTap;
  final VoidCallback? onCreateAnnouncementTap;
  final VoidCallback? onManageAnnouncementsTap;
  final VoidCallback? onManageHouseTypesTap;
  final VoidCallback? onManageUnitsTap;
  final VoidCallback? onManageHomeOwnersTap;
  final VoidCallback? onImportResidentsTap;
  final VoidCallback? onNavigateToDuesTab;
  /// Scroll target for the pending-registrations queue. Owned by the parent
  /// state; when omitted a fresh key is used, which is fine for one-off mounts.
  final GlobalKey? queueAnchorKey;

  const ManagerCockpitView({
    super.key,
    required this.controller,
    this.queueAnchorKey,
    required this.onAddResidentTap,
    this.onInviteResidentsTap,
    this.onCreateAnnouncementTap,
    this.onManageAnnouncementsTap,
    this.onManageHouseTypesTap,
    this.onManageUnitsTap,
    this.onManageHomeOwnersTap,
    this.onImportResidentsTap,
    this.onNavigateToDuesTab,
  });

  @override
  Widget build(BuildContext context) {
    final summary = controller.collectionSummary;
    final pendingList = controller.pendingRegistrations;
    // Stable across rebuilds, so the banner can scroll to the queue below.
    final queueAnchor = queueAnchorKey ?? GlobalKey();
    final isDark = AppColors.isDark(context);
    final nothingBilled = hasNothingBilled(
      summary,
      controller.duesPeriods,
      periodsKnown: controller.duesPeriodsKnown,
    );
    final hasHouseTypes = controller.houseTypes.isNotEmpty;
    final hasUnits =
        controller.homeOwners.isNotEmpty || controller.flatsList.isNotEmpty;
    final hasResidents = controller.homeOwners.any(
      (h) => h.ownerFullName.isNotEmpty || h.isTenantOccupied,
    );
    // Opening debts are not an accrual, so the money figures cannot say (#2084).
    final hasFirstAccrual =
        !controller.duesPeriodsKnown ||
        controller.duesPeriods.any((p) => p.accruedUnitsCount > 0);
    final setupIncomplete =
        !hasHouseTypes || !hasUnits || !hasResidents || !hasFirstAccrual;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SpPageHeader(
          title: 'Yönetim Paneli',
          icon: Icons.apartment,
          subtitle:
              '${controller.userSession.siteName} • ${controller.currentManagedSite?.totalUnits ?? controller.flatsList.length} Daire',
          actions: [
            if (controller.managedSitesList.length > 1)
              PopupMenuButton<String>(
                tooltip: 'Site Değiştir',
                icon: const Icon(Icons.swap_horiz, color: AppColors.accentCyan),
                onSelected: (siteId) {
                  controller.changeManagedSite(siteId);
                },
                itemBuilder: (context) {
                  return controller.managedSitesList.map((site) {
                    return PopupMenuItem<String>(
                      value: site.id,
                      child: Row(
                        children: [
                          Icon(
                            Icons.apartment,
                            size: 16,
                            color: site.id == controller.currentManagedSite?.id
                                ? AppColors.accentCyan
                                : AppColors.textSecondary(context),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              site.name,
                              style: TextStyle(
                                fontWeight: site.id == controller.currentManagedSite?.id
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList();
                },
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        _buildHomeShortcuts(context),
        WaitingApprovalsCard(
          siteName: controller.currentManagedSite?.name ?? '',
          includeAssemblyDecision: true,
        ),
        if (pendingList.isNotEmpty) ...[
          testId(
            'pending_banner_button',
            OutlinedButton.icon(
              key: const Key('pending_banner_button'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(kMinTouchTarget),
                visualDensity: VisualDensity.standard,
                foregroundColor: AppColors.textPrimary(context),
                backgroundColor: AppColors.surface(context),
                side: const BorderSide(color: AppColors.warningFill),
              ),
              icon: const Icon(Icons.how_to_reg_outlined, size: 18),
              label: Text('${pendingList.length} başvuru onay bekliyor'),
              onPressed: () {
                final target = queueAnchor.currentContext;
                if (target != null) Scrollable.ensureVisible(target);
              },
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (onInviteResidentsTap != null)
          testId(
            'btn_invite_resident_link',
            OutlinedButton.icon(
              key: const Key('btn_invite_resident_link'),
              onPressed: onInviteResidentsTap,
              icon: const Icon(Icons.share_outlined, size: 16),
              label: const Text('Davet Linki'),
            ),
          ),
        const SizedBox(height: AppSpacing.sm),
        if (setupIncomplete)
          ManagerSetupChecklist(
            hasHouseTypes: hasHouseTypes,
            hasUnits: hasUnits,
            hasResidents: hasResidents,
            hasFirstAccrual: hasFirstAccrual,
            onOpeningBalancesClosed: () => controller.fetchSiteManagerOverview(
              siteId: controller.currentManagedSite?.id,
            ),
            onManageHouseTypesTap: onManageHouseTypesTap,
            onManageUnitsTap:
                onManageUnitsTap ??
                () => showBlockUnitsCreatePage(context, controller),
            onImportResidentsTap:
                onImportResidentsTap ??
                () async {
                  final imported = await AppFullscreenPage.push<bool>(
                    context: context,
                    builder: (_) => const PersonImportPage(),
                  );
                  if (imported != true) return;
                  final siteId = controller.currentManagedSite?.id;
                  await Future.wait([
                    controller.fetchBlocks(siteId: siteId),
                    controller.fetchHomeOwners(siteId: siteId),
                    controller.fetchDuesPeriods(),
                    controller.fetchSiteManagerOverview(
                      siteId: siteId,
                      period: controller.selectedDuesMonth,
                      includeAncillaryData: false,
                    ),
                  ]);
                  if (!context.mounted) return;
                  // The import page promises the person list, not the home page.
                  await Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PeopleDirectoryPage(
                        canManagePersons: controller.userSession.hasPermission(
                          'PERSON_MANAGE',
                        ),
                      ),
                    ),
                  );
                },
            onFirstAccrualTap: onNavigateToDuesTab,
          ),
        SimpleModeYearCard(
          periods: controller.duesPeriods,
          onManagePeriods: () =>
              DuesPeriodManagementPage.open(context, controller: controller),
        ),
        const ManagementTermsCard(canManage: true),
        CloseMonthCard(
          periods: controller.duesPeriods,
          host: CloseWizardHost(
            loadSummary: controller.fetchDuesPeriodSummary,
            loadPeriods: controller.fetchDuesPeriods,
            loadOverview: controller.fetchSiteManagerOverview,
          ),
        ),
        // 1. Tahsilat Özeti Card
        Container(
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            gradient: isDark
                ? const LinearGradient(
                    colors: [Color(0xFF1E293B), AppColors.darkBackground],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: isDark ? Colors.black.withValues(alpha: 0.3) : Colors.black.withValues(alpha: 0.04),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  PopupMenuButton<String>(
                    tooltip: 'Dönem Seç',
                    onSelected: (month) {
                      controller.setSelectedDuesMonth(month);
                    },
                    itemBuilder: (context) => controller.availableDuesMonths.map((m) {
                      return PopupMenuItem<String>(
                        value: m,
                        child: Row(
                          children: [
                            if (m == controller.selectedDuesMonth)
                              const Icon(Icons.check, size: 16, color: AppColors.accentCyan)
                            else
                              const SizedBox(width: 16),
                            const SizedBox(width: 8),
                            Text(m),
                          ],
                        ),
                      );
                    }).toList(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.black.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(child: Text(
                            '${controller.selectedDuesMonth} Tahsilat Durumu',
 maxLines: 2,
 overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textPrimary(context),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          )),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_drop_down, size: 18, color: AppColors.accentCyan),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: summary.totalExpected == Decimal.zero && summary.totalAdvanceBalance > Decimal.zero
                          ? AppColors.accentCyan.withValues(alpha: 0.15)
                          : AppColors.accentGreen.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: testId('cockpit_collection_badge', Text(
                      summary.totalExpected == Decimal.zero
                          ? (summary.totalAdvanceBalance > Decimal.zero
                              ? '${formatTry(summary.totalAdvanceBalance)} Avans Mevcut'
                              : (nothingBilled ? 'Henüz tahakkuk yok' : '₺0 Borç — Güncel'))
                          : '${trRate(summary.collectionRate)} Tahsil Edildi',
                      style: TextStyle(
                        color: summary.totalExpected == Decimal.zero && summary.totalAdvanceBalance > Decimal.zero
                            ? AppColors.primaryText(context)
                            : AppColors.successText(context),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    )),
                  ),
                ]),
              const SizedBox(height: 10),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  testId('cockpit_collected_amount', Text(
                    formatTry(summary.totalCollected),
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                    ),
                  )),
                  const SizedBox(width: 8),
                  testId('cockpit_expected_amount', Text(
                    '/ ${formatTry(summary.totalExpected)}',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 18,
                    ),
                  )),
                  if (summary.totalAdvanceBalance > Decimal.zero) ...[
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.accentCyan.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.accentCyan.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.account_balance_wallet, size: 14, color: AppColors.accentCyan),
                          const SizedBox(width: 5),
                          Text(
                            '+${formatTry(summary.totalAdvanceBalance)} Avans',
                            style: TextStyle(
                              color: AppColors.primaryText(context),
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ]),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: summary.totalExpected == Decimal.zero ? 0.0 : summary.collectionPercentage / 100.0,
                  backgroundColor: AppColors.card(context),
                  valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accentGreen),
                  minHeight: 8,
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  testId(
                    'cockpit_total_units',
                    SpMetricValue(
                      label: AppStrings.totalUnits,
                      value: '${summary.totalUnitsCount}',
                    ),
                  ),
                  testId(
                    'cockpit_paid_units',
                    SpMetricValue(
                      label: AppStrings.periodPaidUnits,
                      value: '${summary.paidUnitsCount}',
                      tone: SpTone.success,
                    ),
                  ),
                  testId(
                    'cockpit_overdue_units',
                    SpMetricValue(
                      label: AppStrings.overdueUnitsAllPeriods,
                      value: '${summary.overdueUnitsCount}',
                      tone: SpTone.danger,
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      testId(
                        'cockpit_remaining_debt',
                        SpMetricValue(
                          label: AppStrings.remainingDebt,
                          value: formatTry(summary.totalOverdueAmount),
                          tone: SpTone.warning,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          controller.selectedDuesMonth.isEmpty
                              ? 'Tüm dönemler'
                              : '${controller.selectedDuesMonth} dönemi',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (summary.totalAdvanceBalance > Decimal.zero)
                    SpMetricValue(label: 'Toplam Avans', value: formatTry(summary.totalAdvanceBalance), tone: SpTone.info),
                ]),
              OpenReceivableBanner(summary: summary, testIdPrefix: 'cockpit'),
              if (onNavigateToDuesTab != null) ...[
                const SizedBox(height: 14),
                testId('btn_open_unified_dues_center', InkWell(
                  key: const Key('btn_open_unified_dues_center'),
                  onTap: onNavigateToDuesTab,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.accentCyan.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.accentCyan.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.account_balance_wallet_outlined, size: 16, color: AppColors.accentCyan),
                        const SizedBox(width: 8),
                        Flexible(child: Text(
                          'Detaylı Daire Aidat & Kasa Yönetimi',
 maxLines: 2,
 overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.primaryText(context),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        )),
                        const SizedBox(width: 6),
                        const Icon(Icons.arrow_forward, size: 14, color: AppColors.accentCyan),
                      ],
                    ),
                  ),
                )),
              ],
            ],
          ),
        ),

        if (controller.unmatchedBankCount > 0 && onNavigateToDuesTab != null) ...[
          const SizedBox(height: 14),
          testId('dashboard_unmatched_bank_alert', InkWell(
            key: const Key('dashboard_unmatched_bank_alert'),
            onTap: onNavigateToDuesTab,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.accentOrange.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.accentOrange.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.accentOrange.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.sync_problem, color: AppColors.accentOrange, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${controller.unmatchedBankCount} Eşleşmeyen Banka Hareketi Var',
                          style: TextStyle(
                            color: AppColors.textPrimary(context),
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Banka ekstresinden gelen transferleri dairelerle eşleştirmek için dokunun.',
                          style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.accentOrange),
                ],
              ),
            ),
          )),
        ],

        // İşletme projesi (KMK 37 as amended by Law 7579), SPEC-007 R5.
        const SizedBox(height: 14),
        testId('cockpit_operating_budget', InkWell(
          onTap: () => AppFullscreenPage.push<Object?>(
            context: context,
            builder: (ctx) => OperatingBudgetPage(
              siteId: controller.currentManagedSite?.id,
              siteName: controller.currentManagedSite?.name ?? '',
            ),
          ),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: Row(
              children: [
                const Icon(Icons.account_tree_outlined, color: AppColors.accentCyan),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('İşletme Projesi', style: TextStyle(color: AppColors.textPrimary(context), fontSize: SpFontSize.body, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text('Yıllık bütçe, genel kurul onayı, tebliğ ve itirazlar; aidat payları buradan gelir.',
                          style: TextStyle(color: AppColors.textSecondary(context), fontSize: SpFontSize.caption)),
                    ],
                  ),
                ),
                Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.textSecondary(context)),
              ],
            ),
          ),
        )),

        OpenIssueReportsCard(
          key: ValueKey('open_issue_reports_${controller.currentManagedSite?.id}'), // testid-lint: ignore
          siteName: controller.currentManagedSite?.name ?? '',
        ),

        // SPEC-009: expenses, ledger, collections, requests, decisions, analytics, KVKK.
        const SizedBox(height: 14),
        testId('cockpit_finance_hub', InkWell(
          onTap: () => AppFullscreenPage.push<Object?>(
            context: context,
            builder: (ctx) => FinanceHubPage(siteName: controller.currentManagedSite?.name ?? ''),
          ),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: Row(
              children: [
                const Icon(Icons.account_balance_outlined, color: AppColors.accentCyan),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Finans Masası', style: TextStyle(color: AppColors.textPrimary(context), fontSize: SpFontSize.body, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text('Giderler, defter ve hesap raporu, takip dosyaları, talepler, karar defteri ve KVKK kaydı.',
                          style: TextStyle(color: AppColors.textSecondary(context), fontSize: SpFontSize.caption)),
                    ],
                  ),
                ),
                Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.textSecondary(context)),
              ],
            ),
          ),
        )),
        const SizedBox(height: 20),
        // 2. Onay Bekleyen Sakin Başvuruları
        Wrap(
          key: queueAnchor,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 8,
          spacing: 8,
          children: [
            if (pendingList.isNotEmpty)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text(
                    'Onay Bekleyen Başvurular',
 maxLines: 2,
 overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  )),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.warningFill,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: testId('pending_count_badge', Text(
                      '${pendingList.length}',
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                    )),
                  ),
                ],
              ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                AnnouncementActions(
                  onPublish: onCreateAnnouncementTap,
                  onManage: onManageAnnouncementsTap,
                ),
                testId('btn_registration_history', TextButton.icon(
                  key: const Key('btn_registration_history'),
                  onPressed: () => AppFullscreenPage.push<void>(
                    context: context,
                    builder: (_) => RegistrationHistoryPage(
                      load: () => controller.residentsController.registrationHistory(
                        controller.currentManagedSite?.id,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.history, size: 16),
                  label: const Text('Başvuru Geçmişi', style: TextStyle(fontSize: 12)),
                )),
                if (onManageHomeOwnersTap != null)
                  testId('btn_cockpit_manage_residents', TextButton.icon(
                    key: const Key('btn_cockpit_manage_residents'),
                    onPressed: onManageHomeOwnersTap,
                    icon: const Icon(Icons.people_alt_outlined, size: 16, color: AppColors.accentSky),
                    label: Text(
                      'Sakin & Malik Listesi',
                      style: TextStyle(color: AppColors.primaryText(context), fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  )),
                if (onManageHouseTypesTap != null)
                  testId('btn_cockpit_house_types', TextButton.icon(
                    onPressed: onManageHouseTypesTap,
                    icon: const Icon(Icons.home_work_outlined, size: 16, color: AppColors.accentPurple),
                    label: Text(
                      'Konut Tipleri & Tarifeler',
                      style: TextStyle(color: AppColors.purpleText(context), fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  )),
                testId('btn_cockpit_add_resident', TextButton.icon(
                  onPressed: onAddResidentTap,
                  icon: const Icon(Icons.add, size: 16, color: AppColors.accentCyan),
                  label: Text(
                    'Manuel Sakin Ekle',
                    style: TextStyle(color: AppColors.primaryText(context), fontSize: 12),
                  ),
                )),
              ],
            ),
          ],
        ),

        const SizedBox(height: 8),

        if (pendingList.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: Row(
              children: [
                const Icon(Icons.how_to_reg_outlined, color: AppColors.accentCyan, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Onay Bekleyen Başvuru Bulunmuyor',
                        style: TextStyle(color: AppColors.textPrimary(context), fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Kat malikleri davet bağlantısıyla başvurduğunda burada listelenir. Doğrudan sakin kaydetmek için "Manuel Sakin Ekle" butonunu kullanabilirsiniz.',
                        style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          ...pendingList.map((req) => _buildPendingRequestCard(context, req)),
        if (controller.currentManagedSite == null && controller.managedSitesList.isEmpty) ...[
          const SizedBox(height: 16),
          _buildNoSiteGuidance(context),
        ] else if (controller.availableDuesMonths.isEmpty) ...[
          const SizedBox(height: 16),
          _buildNoPeriodGuidance(context),
        ],
      ],
    );
  }

  Widget _buildNoSiteGuidance(BuildContext context) {
    return const SpGuidanceCard(
      icon: Icons.apartment_outlined,
      tone: SpTone.warning,
      title: AppStrings.noManagedSiteTitle,
      message: 'Sistemde henüz kayıtlı bir site bulunmuyor. Yönetici kokpitini kullanmak için lütfen yeni bir site tanımlayınız.',
    );
  }

  Widget _buildNoPeriodGuidance(BuildContext context) {
    return const SpGuidanceCard(
      icon: Icons.event_busy_outlined,
      tone: SpTone.info,
      tonedBorder: true,
      title: 'Aidat Takibi İçin Dönem Bulunmuyor',
      message: 'Sitenizde daire bazlı aidat borçlarını ve ödeme durumlarını takip edebilmek için öncelikle "Aidat Yönetimi" sekmesinden bir aidat dönemi oluşturmanız gerekmektedir.',
    );
  }
}
