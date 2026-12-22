import 'package:sitepulse_design_system/ui/design_system/sp_page_header.dart';

import '../../testing/test_id.dart';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../dashboard/dashboard_controller.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';

import '../features/capital_projects/views/capital_projects_view.dart';
import '../features/payments/views/payment_tracking_page.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';

import '../features/dues_governance/widgets/dues_governance_entry.dart';
import '../features/payments/widgets/collections_workspace_panel.dart';
import '../payments/finance_hub_page.dart';
import 'app_fullscreen_page.dart';
import 'dues/dues_accrual_dialog.dart';
import 'dues/dues_flats_section.dart';
import 'dues/dues_period_management_page.dart';
import 'dues/dues_period_matrix.dart';
import 'dues/dues_statement_import.dart';
import 'dues/dues_unmatched_section.dart';

class DuesManagementView extends StatefulWidget {
  final DashboardController controller;
  final int initialSegment;
  final void Function({String? unitId})? onOpenResidents;

  const DuesManagementView({
    super.key,
    required this.controller,
    this.initialSegment = 0,
    this.onOpenResidents,
  });

  @override
  State<DuesManagementView> createState() => _DuesManagementViewState();
}

class _DuesManagementViewState extends State<DuesManagementView> {
  // 0: Daire Aidat Durumları, 1: Canlı Kasa & Tahsilat, 2: Borç Yaşlandırma, 3: Eşleşmeyenler
  late int _activeSegment;
  String _searchQuery = '';

  /// Period the collections workspace opens filtered to (set by the period table link).
  String? _workspacePeriod;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _activeSegment = widget.initialSegment;
    widget.controller.fetchReconciliationQueue();
    widget.controller.fetchBankAccount();
    widget.controller.fetchDuesPeriods();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Opens [index], or reloads it when it is already active.
  ///
  /// A segment that is opened fresh builds its widget, which loads itself; that
  /// keeps one user action to one request. Re-selecting the active segment is
  /// the refresh gesture the segment tabs and the payment action have always
  /// offered, so it reloads the segment in place.
  void _selectSegment(int index) {
    if (index == _activeSegment) {
      _refreshSegment(index);
      return;
    }
    setState(() => _activeSegment = index);
    if (index == 2 || index == 4) _refreshSegment(index);
  }

  void _refreshSegment(int index) {
    if (index == 1) widget.controller.fetchPaymentStream();
    if (index == 2) widget.controller.fetchDebtAgingReport();
    if (index == 4) widget.controller.fetchCapitalProjects();
  }

  void _showUnmatched() {
    if (mounted) setState(() => _activeSegment = 3);
  }

  void _nextMonth() {
    final months = widget.controller.availableDuesMonths;
    if (months.isEmpty) return;
    final currentIdx = months.indexOf(widget.controller.selectedDuesMonth);
    if (currentIdx > 0) {
      widget.controller.setSelectedDuesMonth(months[currentIdx - 1]);
    }
  }

  void _prevMonth() {
    final months = widget.controller.availableDuesMonths;
    if (months.isEmpty) return;
    final currentIdx = months.indexOf(widget.controller.selectedDuesMonth);
    if (currentIdx != -1 && currentIdx < months.length - 1) {
      widget.controller.setSelectedDuesMonth(months[currentIdx + 1]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final summary = widget.controller.currentMonthSummary;
    final selectedMonth = widget.controller.selectedDuesMonth;
    final unmatchedItems = widget.controller.unmatchedBankTransactions;

    // Filtered flats for the month
    final flats = widget.controller.currentMonthFlats.where((f) {
      if (_searchQuery.isEmpty) return true;
      final query = _searchQuery.toLowerCase();
      final desc = f.flatDesc.toLowerCase();
      final name = f.residentName.toLowerCase();
      return desc.contains(query) || name.contains(query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SpPageHeader(
          title: 'Aidat ve Tahsilat Yönetimi',
          icon: Icons.account_balance_wallet_outlined,
          subtitle: widget.controller.userSession.siteName,
          actions: [
            testId(
              'btn_open_accrual_dialog',
              ElevatedButton.icon(
                onPressed:
                    widget.controller.flatsList.isEmpty ||
                        !widget.controller.canAccrueSelectedDuesPeriod
                    ? null
                    : () => showAccrueDuesDialog(context, widget.controller),
                icon: const Icon(Icons.event_repeat, size: 14),
                label: const Text(
                  'Toplu Aidat Tahakkuku',
                  style: TextStyle(fontSize: 12),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.successFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            testId(
              'btn_open_bank_import',
              ElevatedButton.icon(
                onPressed: () => showStatementImportOptions(
                  context,
                  widget.controller,
                  _showUnmatched,
                ),
                icon: const Icon(Icons.upload_file, size: 14),
                label: const Text(
                  'Excel / Ekstre Yükle',
                  style: TextStyle(fontSize: 12),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            testId(
              'action_payment_tracking',
              ElevatedButton.icon(
                key: const Key('action_payment_tracking'),
                onPressed: () => _selectSegment(1),
                icon: const Icon(Icons.account_balance_wallet, size: 14),
                label: const Text(
                  'Tahsilat & Kasa Takibi',
                  style: TextStyle(fontSize: 12),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            testId(
              'btn_dues_more_actions',
              PopupMenuButton<String>(
                tooltip: 'Diğer Kasa İşlemleri',
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (val) {
                  if (val == 'manual_cash') {
                    PaymentTrackingActions.openRecordManualPayment(
                      context,
                      controller: widget.controller,
                      targetPeriod: _activeSegment == 0 ? selectedMonth : null,
                      periodFlats: widget.controller.currentMonthFlats,
                      onSaved: () => setState(() {}),
                    );
                  } else if (val == 'virman') {
                    PaymentTrackingActions.openInterLedgerTransfer(
                      context,
                      controller: widget.controller,
                      onCompleted: () => setState(() {}),
                    );
                  } else {
                    DuesGovernanceEntry.handleMenuAction(
                      context,
                      val,
                      siteId: widget.controller.currentManagedSite?.id,
                      siteName: widget.controller.userSession.siteName,
                    );
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    value: 'manual_cash',
                    child: Row(
                      children: [
                        const Icon(
                          Icons.payments_outlined,
                          size: 16,
                          color: AppColors.accentGreen,
                        ),
                        const SizedBox(width: 8),
                        testId(
                          'menu_item_manual_cash',
                          const Text(
                            'Nakit / Manuel Tahsilat',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'virman',
                    child: testId(
                      'menu_item_virman',
                      const Row(
                        children: [
                          Icon(
                            Icons.swap_horiz,
                            size: 16,
                            color: Colors.indigo,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Virman (Aidat ⇄ Demirbaş)',
                            style: TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ...DuesGovernanceEntry.menuItems(ctx),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        if (widget.controller.userSession.siteName.isEmpty &&
            widget.controller.currentManagedSite == null) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.accentOrange.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.accentOrange.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  SpIcons.info,
                  color: AppColors.accentOrange,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tanımlı veya seçili bir site bulunamadı. Lütfen yeni bir site tanımlayınız.',
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        // 3. Segmented Navigation: 4 Segments (Daire Borçları, Canlı Kasa, Borç Yaşlandırma, Banka Eşleşmeyenler)
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= AppBreakpoints.medium
                  ? 5
                  : 2;
              final tabWidth =
                  (constraints.maxWidth - AppSpacing.xs * (columns - 1)) /
                  columns;
              return Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  SizedBox(
                    width: tabWidth,
                    child: _buildSegmentTab(0, 'Daire Aidat Durumları'),
                  ),
                  SizedBox(
                    width: tabWidth,
                    child: _buildSegmentTab(1, 'Canlı Kasa'),
                  ),
                  SizedBox(
                    width: tabWidth,
                    child: _buildSegmentTab(2, 'Yaşlandırma'),
                  ),
                  SizedBox(
                    width: tabWidth,
                    child: _buildSegmentTab(
                      3,
                      'Eşleşmeyenler',
                      count: unmatchedItems.length,
                    ),
                  ),
                  SizedBox(
                    width: tabWidth,
                    child: _buildSegmentTab(4, 'Demirbaş & Yatırım'),
                  ),
                ],
              );
            },
          ),
        ),

        const SizedBox(height: AppSpacing.lg),

        // 1. Header: Month Selector & Upload Button
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            // Month Selector Pill
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Önceki ay',
                    icon: const Icon(Icons.chevron_left, size: 20),
                    onPressed: _prevMonth,
                  ),
                  Expanded(
                    child: PopupMenuButton<String>(
                      initialValue: selectedMonth.isNotEmpty
                          ? selectedMonth
                          : null,
                      onSelected: (m) {
                        if (m.isNotEmpty) {
                          widget.controller.setSelectedDuesMonth(m);
                        }
                      },
                      itemBuilder: (ctx) {
                        if (widget.controller.availableDuesMonths.isEmpty) {
                          return [
                            const PopupMenuItem<String>(
                              value: '',
                              enabled: false,
                              child: Text('Henüz aidat dönemi yok'),
                            ),
                          ];
                        }
                        return widget.controller.availableDuesMonths.map((m) {
                          return PopupMenuItem<String>(
                            value: m,
                            child: Text(
                              m,
                              style: TextStyle(
                                fontWeight: m == selectedMonth
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          );
                        }).toList();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.calendar_month_outlined,
                              size: 16,
                              color: AppColors.accentCyan,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                selectedMonth.isNotEmpty
                                    ? selectedMonth
                                    : 'Henüz Aidat Dönemi Yok',
                                style: TextStyle(
                                  color: AppColors.textPrimary(context),
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.arrow_drop_down, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Sonraki ay',
                    icon: const Icon(Icons.chevron_right, size: 20),
                    onPressed: _nextMonth,
                  ),
                ],
              ),
            ),
          ],
        ),

        if (widget.controller.duesPeriods.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          DuesPeriodOverview(
            periods: widget.controller.duesPeriods,
            selectedMonth: selectedMonth,
            loadCollection: widget.controller.fetchDuesPeriodCollection,
            collectionUpdates: widget.controller.paymentsController,
            onSelectMonth: widget.controller.setSelectedDuesMonth,
            onManage: () => DuesPeriodManagementPage.open(
              context,
              controller: widget.controller,
              collectionUpdates: widget.controller.paymentsController,
              onOpenCollections: (periodName) {
                widget.controller.setSelectedDuesMonth(periodName);
                _workspacePeriod = periodName;
                _selectSegment(2);
              },
            ),
          ),
        ],
        const SizedBox(height: 16),

        // 2. Monthly Financial KPI Summary Card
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
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              width: 1.5,
            ),
          ),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                runAlignment: WrapAlignment.spaceBetween,
                runSpacing: AppSpacing.xs,
                children: [
                  Text(
                    '$selectedMonth Tahsilat Performansı',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accentGreen.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      summary.totalExpected == Decimal.zero
                          ? '₺0 Borç — Güncel'
                          : '%${summary.collectionPercentage} Tahsil Edildi',
                      style: TextStyle(
                        color: AppColors.successText(context),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  Text(
                    formatTry(summary.totalCollected),
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '/ ${formatTry(summary.totalExpected)} Toplam',
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: summary.totalExpected == Decimal.zero
                      ? 0.0
                      : summary.collectionPercentage / 100.0,
                  backgroundColor: AppColors.card(context),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.accentGreen,
                  ),
                  minHeight: 6,
                ),
              ),
              const SizedBox(height: 14),
              // Summary metrics wrap when the available width is compact.
              Wrap(
                spacing: AppSpacing.xl,
                runSpacing: AppSpacing.md,
                children: [
                  SpMetricValue(
                    label: AppStrings.totalUnits,
                    value: '${summary.totalUnitsCount}',
                  ),
                  SpMetricValue(
                    label: 'Ödeyen Kişi',
                    value: '${summary.paidUnitsCount} Daire',
                    tone: SpTone.success,
                  ),
                  SpMetricValue(
                    label: 'Ödemeyen / Geciken',
                    value: '${summary.overdueUnitsCount} Daire',
                    tone: SpTone.danger,
                  ),
                  SpMetricValue(
                    label: AppStrings.remainingDebt,
                    value: formatTry(summary.totalOverdueAmount),
                    tone: SpTone.warning,
                  ),
                ],
              ),
              if (summary.hasOlderDebt) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: SpTone.danger.tint(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: SpTone.danger
                          .accent(context)
                          .withValues(alpha: 0.3),
                    ),
                  ),
                  child: Wrap(
                    spacing: AppSpacing.xl,
                    runSpacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      testId(
                        'dues_total_open_receivable',
                        SpMetricValue(
                          label: 'Toplam Açık Alacak (Tüm Dönemler)',
                          value: formatTry(summary.totalOpenReceivable),
                          tone: SpTone.danger,
                        ),
                      ),
                      testId(
                        'dues_total_debt_units',
                        SpMetricValue(
                          label: 'Borçlu Daire',
                          value: '${summary.totalDebtUnitsCount} Daire',
                          tone: SpTone.danger,
                        ),
                      ),
                      Text(
                        'Önceki dönemlerden ${formatTry(summary.olderDebtTotal)} devreden borç dahil',
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 18),

        // 4. Alert Banner if not in Segment 3 and Unmatched Items Exist
        if (_activeSegment != 3 && unmatchedItems.isNotEmpty) ...[
          buttonSemantics(
            child: InkWell(
              onTap: () => setState(() => _activeSegment = 3),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accentOrange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.accentOrange.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: AppColors.accentOrange,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Banka hesabında henüz daireyle eşleşmemiş ${unmatchedItems.length} adet transfer bulunuyor. Daireleri belirlemek için tıklayın.',
                        style: TextStyle(
                          // warningText drops to 4.3:1 on this tinted banner.
                          color: AppColors.textPrimary(context),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.arrow_forward_ios,
                      size: 12,
                      color: AppColors.accentOrange,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],

        // 5. Segment Content
        if (_activeSegment == 0)
          DuesFlatsSection(
            controller: widget.controller,
            flats: flats,
            searchController: _searchController,
            query: _searchQuery,
            onQueryChanged: (query) => setState(() => _searchQuery = query),
            onChanged: () => setState(() {}),
            onOpenResidents: widget.onOpenResidents,
          )
        else if (_activeSegment == 1)
          PaymentStreamWidget(controller: widget.controller, isEmbedded: true)
        else if (_activeSegment == 2)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DebtAgingWidget(controller: widget.controller, isEmbedded: true),
              const SizedBox(height: 16),
              CollectionsWorkspacePanel(
                // Rebuilds the panel when a period link changes its filter; not an automation target.
                // testid-lint: ignore
                key: ValueKey('collections_workspace_$_workspacePeriod'),
                initialPeriod: _workspacePeriod,
                onLegalCaseSelected: () => AppFullscreenPage.push<Object?>(
                  context: context,
                  builder: (ctx) => FinanceHubPage(
                    siteName: widget.controller.currentManagedSite?.name ?? '',
                    initialSection: FinanceSection.collections,
                  ),
                ),
              ),
            ],
          )
        else if (_activeSegment == 3)
          DuesUnmatchedSection(
            controller: widget.controller,
            unmatchedItems: unmatchedItems,
          )
        else
          CapitalProjectsView(controller: widget.controller),
      ],
    );
  }

  Widget _buildSegmentTab(int index, String label, {int count = 0}) {
    final isSelected = _activeSegment == index;
    return testId(
      'segment_tab_$index',
      selectableSemantics(
        selected: isSelected,
        child: InkWell(
          key: Key('segment_tab_$index'),
          onTap: () => _selectSegment(index),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            decoration: BoxDecoration(
              color: isSelected ? AppColors.primaryFill : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: isSelected
                          ? Colors.white
                          : AppColors.textSecondary(context),
                      fontSize: 12,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                    ),
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected ? Colors.white : AppColors.warningFill,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        color: isSelected
                            ? AppColors.primaryFill
                            : Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
