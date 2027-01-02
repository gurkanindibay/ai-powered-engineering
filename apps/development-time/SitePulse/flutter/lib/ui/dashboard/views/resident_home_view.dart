import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import '../../components/hero_balance_card.dart';
import '../../features/residents/widgets/resident_actions_row.dart';
import '../../features/capital_projects/views/resident_capital_project_pages.dart';
import '../../components/unit_matching_criteria_card.dart';
import '../../design_system/sp_feedback.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_page_header.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';

import '../../payments/resident_statement_page.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../dashboard_controller.dart';
import '../dialogs/community_dialogs.dart';
import '../dialogs/receipt_dialogs.dart';
import '../dialogs/resident_dues_dialogs.dart';
import 'account_activity_section.dart';
import 'unit_household_card.dart';
import 'past_units_card.dart';

/// Resident / owner home: balance and how to pay first, then activity and household.
class ResidentHomeView extends StatefulWidget {
  final DashboardController controller;
  final bool isOwner;

  const ResidentHomeView({
    super.key,
    required this.controller,
    required this.isOwner,
  });

  @override
  State<ResidentHomeView> createState() => _ResidentHomeViewState();
}

class _ResidentHomeViewState extends State<ResidentHomeView> {
  bool _isLoadingCapitalProjectDetails = false;

  Future<void> _switchUnit(MyUnit unit) async {
    final load = widget.controller.residentDashboardLoad..markUnanswered();
    await widget.controller.switchUnit(unit);
    if (mounted && !load.isAnswered(unit.unitId)) {
      SpToast.error(context, AppStrings.unitSwitchFailed);
    }
  }

  Future<void> _openCapitalProjectDetails(CapitalDuesSummary summary) async {
    if (_isLoadingCapitalProjectDetails) return;
    setState(() => _isLoadingCapitalProjectDetails = true);
    try {
      final details = await widget.controller
          .fetchResidentCapitalProjectDetails(summary.projectId);
      if (!mounted) return;
      if (details == null) {
        SpToast.error(context, 'Demirbaş proje detayları şu anda alınamıyor.');
        return;
      }
      await AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => ResidentCapitalProjectDetailsPage(
          details: details,
          outstandingBalance: summary.outstandingBalance,
          flatDues: widget.controller.duesList,
          onPay: () async {
            await _openStatementToPay();
            final left = widget.controller.capitalDues
                .where((d) => d.projectId == summary.projectId)
                .fold(Decimal.zero, (sum, d) => sum + d.outstandingBalance);
            return (
              outstandingBalance: left,
              flatDues: widget.controller.duesList,
            );
          },
          onPayInstallment: (dueId) async {
            await _openStatementToPay(preselectedDueIds: {dueId});
            final left = widget.controller.capitalDues
                .where((d) => d.projectId == summary.projectId)
                .fold(Decimal.zero, (sum, d) => sum + d.outstandingBalance);
            return (
              outstandingBalance: left,
              flatDues: widget.controller.duesList,
            );
          },
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoadingCapitalProjectDetails = false);
    }
  }

  Future<void> _openStatementToPay({
    Set<String> preselectedDueIds = const {},
  }) async {
    final unit = widget.controller.activeUnit;
    await AppFullscreenPage.push<Object?>(
      context: context,
      builder: (_) => ResidentStatementPage(
        unitId: unit.id,
        subtitle: unit.displayLabel,
        initialSelectedDueIds: preselectedDueIds,
      ),
    );
    await widget.controller.fetchResidentDashboard(unit.id);
  }

  /// Wide screens (>= 840 dp) use two columns so the page is not one stretched phone column.
  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final isOwner = widget.isOwner;
    final dues = controller.primaryDues;
    final isHistorical = controller.activeUnitIsHistorical;
    final hasNoActiveView =
        controller.activeUnit.id.isEmpty ||
        (isHistorical && dues.totalAmount <= Decimal.zero);
    if (hasNoActiveView) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SpPageHeader(
            title: isOwner ? 'Dairem' : 'Sakin Paneli',
            icon: Icons.home_outlined,
            subtitle: controller.userSession.siteName,
          ),
          const SizedBox(height: AppSpacing.lg),
          const NoActiveUnitGuidanceCard(),
          const PastUnitsCard(),
          const SizedBox(height: 18),
          AccountActivitySection(controller: controller),
        ],
      );
    }
    final unit = controller.activeUnit;
    final statementSubtitle = unit.displayLabel.isEmpty
        ? unit.siteName
        : '${unit.displayLabel} • ${unit.siteName}';
    final primary = <Widget>[
      _buildStatementEntryCard(context, unit.id, statementSubtitle),
      const SizedBox(height: 16),
      if (isHistorical) ...[
        SpGuidanceCard(
          icon: Icons.history,
          tone: SpTone.warning,
          tonedBorder: true,
          title: unit.displayLabel.isEmpty
              ? 'Geçmiş Dönem Borcu'
              : 'Geçmiş Daire Borcu (${unit.displayLabel})',
          message: 'Bu dairedeki ikametiniz sona ermiş olsa da adınıza tahakkuk eden ödenmemiş borçlar bulunmaktadır. Hesap Ekstresi üzerinden borçlarınızı seçip ödeyebilirsiniz.',
        ),
        const SizedBox(height: 12),
      ],
      ResidentActionsRow(
        isOwner: isOwner,
        isHistoricalUnit: isHistorical,
        canInvite: controller.canInviteToActiveHousehold,
        onReceiptsTap: () => showReceiptsDialog(context, controller),
        onInviteTap: controller.generateUnitInviteLink,
        onRequestsTap: () => showIssueReportDialog(context, controller),
        onAnnouncementsTap: () => showAnnouncementsDialog(context, controller),
        announcementCount: controller.announcementCount,
      ),
      const SizedBox(height: 16),
      HeroBalanceCard(
        dues: dues,
        showOwnerBadge: isOwner && !isHistorical,
        jointlyLiableTotal: isOwner && !isHistorical
            ? unit.jointlyLiableTotal
            : null,
        myUnits: isHistorical ? const [] : controller.myUnits,
        unitId: unit.id,
        onSwitchUnit: _switchUnit,
        siteName: unit.siteName,
        unitName: unit.displayLabel,
        isOffline: controller.isOffline,
        advancePayment: isHistorical ? Decimal.zero : unit.advancePayment,
        virtualIban: isHistorical ? null : unit.virtualIban,
        isHistoricalUnit: isHistorical,
        capitalDues: isOwner && !isHistorical
            ? controller.capitalDues
            : const [],
        onCapitalProjectPressed: isOwner && !isHistorical
            ? _openCapitalProjectDetails
            : null,
        isLoadingCapitalProjectDetails: _isLoadingCapitalProjectDetails,
        onPayPressed: isHistorical
            ? () => _openStatementToPay()
            : () => showPaymentDialog(context, controller, dues),
        // Without a debt there is one account screen: the statement.
        onDetailPressed: isHistorical || dues.totalAmount <= Decimal.zero
            ? _openStatementToPay
            : () => showDuesDetailDialog(context, controller, dues),
      ),
      if (controller.isHomeResident && !isHistorical) ...[
        const SizedBox(height: 12),
        TenantCapitalProjectsGuidance(
          projects: controller.residentCapitalProjects,
        ),
      ],
      // Tells automation the values above will not change any more. It is a
      // node of its own: Flutter does not repaint the DOM when only an identifier changes.
      if (kE2E && controller.residentDashboardLoad.isAnswered(unit.id))
        testId('resident_dashboard_ready', const SizedBox(width: 1, height: 1)),
    ];
    final secondary = <Widget>[
      AccountActivitySection(controller: controller),
      if (!isHistorical) ...[
        const SizedBox(height: 16),
        UnitHouseholdCard(controller: controller),
        const SizedBox(height: 16),
        UnitMatchingCriteriaCard(controller: controller),
      ] else
        const PastUnitsCard(),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= AppBreakpoints.expanded) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SpPageHeader(
                title: isOwner ? 'Dairem' : 'Sakin Paneli',
                icon: Icons.home_outlined,
                subtitle: controller.userSession.siteName,
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xl),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: secondary,
                    ),
                  ),
                ],
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SpPageHeader(
              title: isOwner ? 'Dairem' : 'Sakin Paneli',
              icon: Icons.home_outlined,
              subtitle: controller.userSession.siteName,
            ),
            const SizedBox(height: AppSpacing.lg),
            ...primary,
            const SizedBox(height: 18),
            ...secondary,
          ],
        );
      },
    );
  }

  /// Entry to the account statement (aging, penalty, receipts as PDF), SPEC-007 R2.
  Widget _buildStatementEntryCard(
    BuildContext context,
    String unitId,
    String subtitle,
  ) {
    final jointlyLiable = widget.controller.activeUnit.jointlyLiableTotal;
    return testId(
      'resident_statement_entry',
      MergeSemantics(
        child: Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              await AppFullscreenPage.push<Object?>(
                context: context,
                builder: (ctx) =>
                    ResidentStatementPage(unitId: unitId, subtitle: subtitle),
              );
              // A card payment may have been made there: reload the receipts.
              await widget.controller.fetchResidentDashboard(unitId);
            },
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.account_balance_wallet_outlined,
                    color: AppColors.accentCyan,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hesap Ekstresi',
                          style: TextStyle(
                            color: AppColors.textPrimary(context),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Borç yaşlandırma, gecikme tazminatı ve makbuz PDF\'leri',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: SpFontSize.caption,
                          ),
                        ),
                        if (jointlyLiable > Decimal.zero) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Kiracı borcundan müşterek sorumluluk (KMK 22): '
                            '${formatTry(jointlyLiable)}',
                            style: TextStyle(
                              color: AppColors.textPrimary(context),
                              fontSize: SpFontSize.caption,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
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
      ),
    );
  }
}
