export 'capital_project_wizard_page.dart';
export 'record_disbursement_page.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';

import '../../../../l10n/presubmit_strings.dart';
import '../../../../testing/test_id.dart';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/platform_env.dart';

import '../../../dashboard/dashboard_controller.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../payments/views/payment_tracking_page.dart';
import '../widgets/capital_projects_subtab_content.dart';
import '../widgets/capital_project_actions.dart';
import '../widgets/capital_projects_widgets.dart';

class CapitalProjectsView extends StatefulWidget {
  final DashboardController controller;

  /// Saves the exported report; defaults to the platform download. Returns
  /// false where the platform cannot save files.
  final bool Function(String filename, List<int> bytes) saveExport;

  const CapitalProjectsView({
    super.key,
    required this.controller,
    this.saveExport = _downloadAuditCsv,
  });

  static bool _downloadAuditCsv(String filename, List<int> bytes) =>
      downloadBytes(filename, bytes, 'text/csv');

  @override
  State<CapitalProjectsView> createState() => _CapitalProjectsViewState();
}

class _CapitalProjectsViewState extends State<CapitalProjectsView> {
  int _activeSubTab = 0; // 0: Taksit Planı & Tahakkuk, 1: Kat Malikleri Payları, 2: Müteahhit Hakedişleri
  final _projectDetailsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // Reload on entry so collections recorded elsewhere (manual dues
    // collection, reconciliation) update the reserve without a browser reload.
    // Test mode keeps its in-memory fixtures unless the list is empty.
    final controller = widget.controller;
    if (!controller.isTestMode || controller.capitalProjects.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) controller.fetchCapitalProjects();
      });
    }
  }

  void _selectSubTab(int index) {
    ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    setState(() => _activeSubTab = index);
  }

  Future<void> _openProjectWizard() async {
    final created = await openCapitalProjectWizard(
      context,
      createProject: widget.controller.createCapitalProject,
      siteUnitIds: widget.controller.homeOwners.map((h) => h.unitId),
      activeProject: widget.controller.activeCapitalProject,
    );
    if (created == null || !mounted) return;
    setState(() => _activeSubTab = 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _projectDetailsKey.currentContext;
      if (target != null) Scrollable.ensureVisible(target, alignment: 0.05);
    });
  }

  void _collectShare(
    String projectId,
    String projectTitle,
    UnitCapitalShareItem share,
  ) {
    ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    final accruedDebt = share.currentOwnerAccruedDebt;
    PaymentTrackingActions.openRecordManualPayment(
      context,
      controller: widget.controller,
      initialUnitId: share.unitId,
      initialRole: 'OWNER',
      initialDueIds: share.currentOwnerDueIds,
      initialAmount: accruedDebt > Decimal.zero ? accruedDebt : null,
      targetExpenseType: ExpenseType.capitalDues.code,
      targetProjectTitle: projectTitle,
      onSaved: () {
        if (mounted) {
          widget.controller.fetchUnitCapitalShares(projectId);
          widget.controller.fetchCapitalProjects();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final projects = widget.controller.capitalProjects;
        final activeProj = widget.controller.activeCapitalProject;
        final installments = widget.controller.capitalInstallments;
        final disbursements = widget.controller.capitalDisbursements;
        final shares = widget.controller.unitCapitalShares;

        // Cumulative Totals across all active projects
        Decimal totalBudgetSum = Decimal.zero;
        Decimal totalCollectedSum = Decimal.zero;
        Decimal totalDisbursedSum = Decimal.zero;
        Decimal totalReserveFund = Decimal.zero;

        for (final p in projects) {
          if (p.status != 'CANCELLED') totalBudgetSum += p.totalBudget;
          totalCollectedSum += p.collectedAmount;
          totalDisbursedSum += p.disbursedAmount;
        }
        totalReserveFund = totalCollectedSum - totalDisbursedSum;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Legal Directive & Statutory Notice Banner
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: AppSpacing.md,
              ),
              decoration: BoxDecoration(
                color: AppColors.accentCyan.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(AppRadius.control),
                border: Border.all(
                  color: AppColors.accentCyan.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.verified_user_rounded,
                    color: AppColors.accentCyan,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '634 Sayılı Kat Mülkiyeti Kanunu (KMK 20/b) Standardı: Demirbaş ve yenileme giderleri yasal olarak doğrudan kat maliklerine borçlandırılır; bağımsız hesap havuzunda toplanır.',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize:
                            Theme.of(context).textTheme.bodySmall?.fontSize ??
                            12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 2. Reserve Fund Treasury Metrics KPI Header
            Container(
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: AppColors.card(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Buttons move to their own line when they do not fit.
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              decoration: BoxDecoration(
                                color: AppColors.accentCyan.withValues(
                                  alpha: 0.12,
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppRadius.chip,
                                ),
                              ),
                              child: const Icon(
                                Icons.account_balance,
                                color: AppColors.accentCyan,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Demirbaş & Yatırım Rezerv Fonu',
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (activeProj != null) ...[
                          testId(
                            'btn_export_capital_audit',
                            OutlinedButton.icon(
                              key: const Key('btn_export_capital_audit'),
                              onPressed: () => exportCapitalProjectAudit(
                                context,
                                (id) => widget.controller
                                    .exportCapitalProjectAudit(id),
                                widget.saveExport,
                                activeProj.id,
                              ),
                              icon: const Icon(Icons.download, size: 16),
                              label: const Text(
                                'Denetim Raporu (CSV)',
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                          ),
                        ],
                        if (widget.controller.activeCapitalProject
                            case final active?
                            when active.projectStatus !=
                                CapitalProjectStatus.cancelled)
                          CapitalProjectActions(
                            controller:
                                widget.controller.capitalProjectsController,
                            project: active,
                          ),
                        testId(
                          'btn_open_capital_project_wizard',
                          ElevatedButton.icon(
                            key: const Key('btn_open_capital_project_wizard'),
                            onPressed: _openProjectWizard,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryFill,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: AppSpacing.sm,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              elevation: 0,
                            ),
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text(
                              'Yeni Proje Başlat',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth > 650;
                      if (isWide) {
                        return Row(
                          children: [
                            Expanded(
                              child: buildCapitalProjectMetricTile(
                                context,
                                'Toplam Bütçe',
                                formatTry(totalBudgetSum),
                                Icons.calculate_outlined,
                                AppColors.textPrimary(context),
                                metricId: 'budget',
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: buildCapitalProjectMetricTile(
                                context,
                                'Tahsil Edilen',
                                formatTry(totalCollectedSum),
                                Icons.arrow_downward_rounded,
                                AppColors.accentGreen,
                                metricId: 'collected',
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: buildCapitalProjectMetricTile(
                                context,
                                'Hakediş Ödemeleri',
                                formatTry(totalDisbursedSum),
                                Icons.arrow_upward_rounded,
                                AppColors.accentOrange,
                                metricId: 'disbursed',
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: buildCapitalProjectMetricTile(
                                context,
                                'Kalan Rezerv Fon',
                                formatTry(totalReserveFund),
                                Icons.shield_outlined,
                                AppColors.accentCyan,
                                metricId: 'reserve',
                                isHighlight: true,
                              ),
                            ),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: buildCapitalProjectMetricTile(
                                  context,
                                  'Toplam Bütçe',
                                  formatTry(totalBudgetSum),
                                  Icons.calculate_outlined,
                                  AppColors.textPrimary(context),
                                  metricId: 'budget',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: buildCapitalProjectMetricTile(
                                  context,
                                  'Tahsil Edilen',
                                  formatTry(totalCollectedSum),
                                  Icons.arrow_downward_rounded,
                                  AppColors.accentGreen,
                                  metricId: 'collected',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: buildCapitalProjectMetricTile(
                                  context,
                                  'Hakediş Ödemeleri',
                                  formatTry(totalDisbursedSum),
                                  Icons.arrow_upward_rounded,
                                  AppColors.accentOrange,
                                  metricId: 'disbursed',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: buildCapitalProjectMetricTile(
                                  context,
                                  'Kalan Rezerv Fon',
                                  formatTry(totalReserveFund),
                                  Icons.shield_outlined,
                                  AppColors.accentCyan,
                                  metricId: 'reserve',
                                  isHighlight: true,
                                ),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    PresubmitStrings.reserveCardScopeNote,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textSecondary(context)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 3. Projects Selector Strip
            if (projects.isNotEmpty) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: projects.map((proj) {
                    final isSelected = activeProj?.id == proj.id;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8.0),
                      child: testId(
                        'project_tab_${proj.id}',
                        InkWell(
                          key: Key('project_tab_${proj.id}'),
                          onTap: () =>
                              widget.controller.selectCapitalProject(proj),
                          borderRadius: BorderRadius.circular(
                            AppRadius.control,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.accentCyan.withValues(alpha: 0.15)
                                  : AppColors.card(context),
                              borderRadius: BorderRadius.circular(
                                AppRadius.control,
                              ),
                              border: Border.all(
                                color: isSelected
                                    ? AppColors.accentCyan
                                    : AppColors.border(context),
                                width: isSelected ? 1.5 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  capitalProjectCategoryIcon(proj.category),
                                  size: 16,
                                  color: isSelected
                                      ? AppColors.accentCyan
                                      : AppColors.textSecondary(context),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  proj.title,
                                  style: TextStyle(
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                    color: isSelected
                                        ? AppColors.primaryText(context)
                                        : AppColors.textPrimary(context),
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (proj.status == 'CANCELLED') ...[
                                  const SpStatusBadge(
                                    label: 'İptal',
                                    tone: SpTone.danger,
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? AppColors.accentCyan.withValues(
                                            alpha: 0.2,
                                          )
                                        : Colors.grey.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '%${proj.collectionProgressPercentage.toStringAsFixed(0)}',
                                    style: TextStyle(
                                      fontSize: Theme.of(context)
                                          .textTheme
                                          .bodySmall!
                                          .fontSize,
                                      fontWeight: FontWeight.bold,
                                      color: isSelected
                                          ? AppColors.primaryText(context)
                                          : AppColors.textSecondary(context),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // 4. Selected Project Details & Subtabs
            if (activeProj != null) ...[
              Container(
                key: _projectDetailsKey,
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Project Title & Meta Header
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: LayoutBuilder(
                        builder: (context, card) {
                          final narrow =
                              card.maxWidth < AppBreakpoints.compactCard;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: AppColors.accentCyan.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.control,
                                      ),
                                    ),
                                    child: Icon(
                                      capitalProjectCategoryIcon(
                                        activeProj.category,
                                      ),
                                      color: AppColors.accentCyan,
                                      size: 24,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          activeProj.title,
                                          style: TextStyle(
                                            color: AppColors.textPrimary(
                                              context,
                                            ),
                                            fontSize: 17,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Wrap(
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          spacing: 8,
                                          runSpacing: 4,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: AppSpacing.sm,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: AppColors.accentCyan
                                                    .withValues(alpha: 0.15),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                activeProj.categoryLabel,
                                                style: TextStyle(
                                                  color: AppColors.primaryText(
                                                    context,
                                                  ),
                                                  fontSize: Theme.of(context)
                                                      .textTheme
                                                      .bodySmall!
                                                      .fontSize,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              'Dağıtım: ${activeProj.allocationBasisLabel}',
                                              style: TextStyle(
                                                color: AppColors.textSecondary(
                                                  context,
                                                ),
                                                fontSize: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall!
                                                    .fontSize,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!narrow)
                                    CapitalProjectBudget.column(
                                      context,
                                      activeProj,
                                      CrossAxisAlignment.end,
                                    ),
                                ],
                              ),
                              if (narrow) ...[
                                const SizedBox(height: AppSpacing.sm),
                                CapitalProjectBudget.column(
                                  context,
                                  activeProj,
                                  CrossAxisAlignment.start,
                                ),
                              ],
                              if (activeProj.description != null &&
                                  activeProj.description!.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Text(
                                  activeProj.description!,
                                  style: TextStyle(
                                    color: AppColors.textSecondary(context),
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 14),

                              // Progress Bar
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: Text(
                                      'Tahsilat İlerlemesi',
                                      style: TextStyle(
                                        color: AppColors.textSecondary(context),
                                        fontSize: Theme.of(context)
                                            .textTheme
                                            .bodySmall!
                                            .fontSize,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Flexible(
                                    child: Text(
                                      '${formatTry(activeProj.collectedAmount)} / ${formatTry(activeProj.totalBudget)} (%${activeProj.collectionProgressPercentage.toStringAsFixed(1).replaceAll('.', ',')})',
                                      style: TextStyle(
                                        color: AppColors.primaryText(context),
                                        fontSize: Theme.of(context)
                                            .textTheme
                                            .bodySmall!
                                            .fontSize,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value:
                                      (activeProj.collectionProgressPercentage /
                                              100.0)
                                          .clamp(0.0, 1.0),
                                  backgroundColor: Colors.grey.withValues(
                                    alpha: 0.15,
                                  ),
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                        AppColors.accentCyan,
                                      ),
                                  minHeight: 8,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),

                    const Divider(height: 1),

                    // Sub-tabs switcher (Taksit Planı / Kat Malikleri / Müteahhit Hakedişleri)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      color: AppColors.isDark(context)
                          ? Colors.black12
                          : Colors.grey.shade50,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            CapitalProjectsSubTabButton(
                              index: 0,
                              label: 'Taksit Planı (${installments.length})',
                              selected: _activeSubTab == 0,
                              onSelected: _selectSubTab,
                            ),
                            const SizedBox(width: 6),
                            CapitalProjectsSubTabButton(
                              index: 1,
                              label: 'Kat Malikleri (${shares.length})',
                              selected: _activeSubTab == 1,
                              onSelected: _selectSubTab,
                            ),
                            const SizedBox(width: 6),
                            CapitalProjectsSubTabButton(
                              index: 2,
                              label: 'Hakedişler (${disbursements.length})',
                              selected: _activeSubTab == 2,
                              onSelected: _selectSubTab,
                            ),
                          ],
                        ),
                      ),
                    ),

                    const Divider(height: 1),

                    // Sub-tab content
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: CapitalProjectsSubTabContent(
                        activeSubTab: _activeSubTab,
                        project: activeProj,
                        installments: installments,
                        shares: shares,
                        disbursements: disbursements,
                        onAccrueInstallment:
                            (projectId, installmentNumber, budget) =>
                                confirmCapitalInstallmentAccrual(
                                  context,
                                  isMounted: () => mounted,
                                  accrueCapitalInstallment: widget
                                      .controller
                                      .accrueCapitalInstallment,
                                  projectId: projectId,
                                  installmentNumber: installmentNumber,
                                  budget: budget,
                                ),
                        onRecordDisbursement: (id) => openCapitalDisbursement(
                          context,
                          widget.controller.activeCapitalProject,
                          widget.controller.recordCapitalDisbursement,
                          id,
                        ),
                        onCollectShare: (share) => _collectShare(
                          activeProj.id,
                          activeProj.title,
                          share,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              buildCapitalProjectsEmptyState(
                context,
                onStartProject: _openProjectWizard,
              ),
            ],
          ],
        );
      },
    );
  }
}
