import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../repository_registry.dart';
import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../dashboard/dashboard_controller.dart';
import '../../dashboard/dashboard_session_helpers.dart';
import '../../design_system/sp_feedback.dart';
import '../sp_dialog_pages.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';

import '../../design_system/sp_filter_chip.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tonal_button.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../features/payments/views/payment_tracking_page.dart';
import '../../payments/resident_statement_page.dart';
import '../app_fullscreen_page.dart';
import 'dues_accrual_dialog.dart';

/// Per-unit dues status for the selected month, with search and status filter.
class DuesFlatsSection extends StatefulWidget {
  final DashboardController controller;
  final List<FlatPaymentStatus> flats;
  final TextEditingController searchController;
  final String query;
  final ValueChanged<String> onQueryChanged;

  /// Redraws the owning screen after a unit's data was edited.
  final VoidCallback onChanged;
  final void Function({String? unitId})? onOpenResidents;
  final PaymentsPhase3Repository? reminderRepository;

  const DuesFlatsSection({
    super.key,
    required this.controller,
    required this.flats,
    required this.searchController,
    required this.query,
    required this.onQueryChanged,
    required this.onChanged,
    this.onOpenResidents,
    this.reminderRepository,
  });

  @override
  State<DuesFlatsSection> createState() => _DuesFlatsSectionState();
}

class _DuesFlatsSectionState extends State<DuesFlatsSection> {
  final Set<String> _sendingReminderUnitIds = <String>{};

  @override
  Widget build(BuildContext context) {
    final flats = [...widget.flats]
      ..sort((a, b) {
        final aOwes = !a.isPaid || a.hasOlderDebt;
        final bOwes = !b.isPaid || b.hasOlderDebt;
        final paidOrder = (aOwes ? 0 : 1).compareTo(bOwes ? 0 : 1);
        if (paidOrder != 0) return paidOrder;
        final overdueOrder = b.daysOverdue.compareTo(a.daysOverdue);
        if (overdueOrder != 0) return overdueOrder;
        final blockOrder = a.block.compareTo(b.block);
        return blockOrder != 0 ? blockOrder : a.unitNo.compareTo(b.unitNo);
      });
    final currentFilter = widget.controller.flatFilter;
    final monthFlats = widget.controller.monthFlats;
    final totalCount = monthFlats.length;
    final paidCount = filterFlats(monthFlats, 'PAID').length;
    final overdueCount = filterFlats(monthFlats, 'OVERDUE').length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= AppBreakpoints.table;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildToolbar(
              context,
              isWide: isWide,
              currentFilter: currentFilter,
              totalCount: totalCount,
              paidCount: paidCount,
              overdueCount: overdueCount,
            ),
            const SizedBox(height: AppSpacing.md),
            if (widget.controller.selectedDuesMonth.isNotEmpty) ...[
              Text(
                'Daire Aidat Durumları · ${widget.controller.selectedDuesMonth} dönemi',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (flats.isEmpty)
              _buildZeroDataGuidanceCard(
                context,
                widget.controller.selectedDuesMonth,
              )
            else if (isWide)
              _buildDesktopTable(context, flats)
            else
              ...flats.map((flat) => _buildMobileFlatCard(context, flat)),
          ],
        );
      },
    );
  }

  Widget _buildToolbar(
    BuildContext context, {
    required bool isWide,
    required String currentFilter,
    required int totalCount,
    required int paidCount,
    required int overdueCount,
  }) {
    final chips = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        _buildFilterChip(
          'Tümü ($totalCount)',
          'ALL',
          currentFilter,
          SpTone.info,
        ),
        _buildFilterChip(
          'Ödeyen ($paidCount)',
          'PAID',
          currentFilter,
          SpTone.success,
        ),
        _buildFilterChip(
          'Geciken ($overdueCount)',
          'OVERDUE',
          currentFilter,
          SpTone.danger,
        ),
      ],
    );

    final searchField = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: TextFormField(
        textInputAction: TextInputAction.search,
        controller: widget.searchController,
        onChanged: (val) => widget.onQueryChanged(val),
        style: TextStyle(color: AppColors.textPrimary(context), fontSize: 13),
        decoration: InputDecoration(
          labelText: 'Aidat kaydı ara',
          floatingLabelBehavior: FloatingLabelBehavior.always,
          isDense: true,
          icon: const Icon(Icons.search, size: 18),
          hintText: 'Daire No veya Sakin Adı ile Ara...',
          hintStyle: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 12,
          ),
          border: InputBorder.none,
          suffixIcon: widget.query.isNotEmpty
              ? IconButton(
                  tooltip: 'Aramayı temizle',
                  icon: const Icon(SpIcons.close, size: 16),
                  onPressed: () {
                    widget.searchController.clear();
                    widget.onQueryChanged('');
                  },
                )
              : null,
        ),
      ),
    );

    final residentsButton = SpTonalButton(
      id: 'dues_to_residents_module_btn',
      tone: SpTone.info,
      icon: Icons.people_alt_outlined,
      iconColor: SpTone.info.accent(context),
      foregroundColor: AppColors.primaryText(context),
      label: 'Sakinler & Malikler',
      onPressed: () => widget.onOpenResidents?.call(),
    );

    if (isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: chips),
              const SizedBox(width: AppSpacing.sm),
              residentsButton,
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          searchField,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        residentsButton,
        const SizedBox(height: AppSpacing.sm),
        chips,
        const SizedBox(height: AppSpacing.sm),
        searchField,
      ],
    );
  }

  Widget _buildZeroDataGuidanceCard(
    BuildContext context,
    String selectedMonth,
  ) {
    final hasNoPeriods = widget.controller.availableDuesMonths.isEmpty;
    final hasNoFlats = widget.controller.monthFlats.isEmpty;
    final hasNoSite =
        widget.controller.currentManagedSite == null &&
        widget.controller.managedSitesList.isEmpty &&
        widget.controller.userSession.siteName.isEmpty;

    if (hasNoSite) {
      return const SpGuidanceCard(
        icon: Icons.apartment_outlined,
        tone: SpTone.warning,
        title: AppStrings.noManagedSiteTitle,
        message: 'Sistemde kayıtlı bir site bulunamadı. Aidat tahakkuku ve sakin yönetimi yapabilmek için lütfen bir site oluşturunuz.',
      );
    }

    if (hasNoFlats) {
      return const SpGuidanceCard(
        icon: Icons.people_outline,
        tone: SpTone.warning,
        prominent: true,
        title: 'Kayıtlı Daire ve Kat Maliki Bulunmuyor',
        message: 'Aidat tahakkuku yapabilmek ve Sanal IBAN tahsis edebilmek için sitenize blok, bağımsız bölüm ve kat maliki tanımlamanız gerekmektedir.',
        tip: 'Yönetici kokpitinden sakin davet bağlantısı oluşturarak veya manuel ekleme yaparak başlayabilirsiniz.',
      );
    }

    if (hasNoPeriods) {
      return SpGuidanceCard(
        icon: Icons.calendar_today_outlined,
        tone: SpTone.info,
        prominent: true,
        tonedBorder: true,
        title: 'Henüz Aidat Dönemi Oluşturulmadı',
        message: 'Bu sitede henüz aktif veya geçmiş bir aidat tahakkuku bulunmuyor. Dairelerinize düzenli aylık aidat yansıtmak ve banka/FAST tahsilatlarını otomatik eşleştirmek için yeni bir aidat dönemi başlatabilirsiniz.',
        action: ElevatedButton.icon(
          onPressed: () => showAccrueDuesDialog(context, widget.controller),
          icon: const Icon(Icons.add_circle_outline, size: 18),
          label: const Text('İlk Aidat Dönemini Başlat'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.successFill,
            foregroundColor: AppColors.onFill,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg + 4,
              vertical: AppSpacing.md,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.control),
            ),
          ),
        ),
        tip: 'KMK Madde 20 uyarınca vadesinde ödenmeyen aidatlara aylık %5 gecikme tazminatı uygulanır.',
      );
    }

    // Otherwise: search or filter returned empty
    return SpGuidanceCard(
      icon: Icons.filter_alt_off_outlined,
      tone: SpTone.info,
      title: 'Filtreye Uygun Daire Bulunamadı',
      message:
          'Seçtiğiniz filtre (${widget.controller.flatFilter}) veya arama kriterine uygun daire kaydı bulunmuyor.',
      action: TextButton.icon(
        onPressed: () {
          widget.onQueryChanged('');
          setState(() {});
          widget.controller.setFlatFilter('ALL');
        },
        icon: const Icon(Icons.refresh, size: 16),
        label: const Text('Filtreyi Temizle (Tümü)'),
      ),
    );
  }

  Widget _buildFilterChip(
    String label,
    String filterKey,
    String currentFilter,
    SpTone tone,
  ) {
    return SpFilterChip(
      id: 'dues_filter_$filterKey',
      label: label,
      selected: currentFilter == filterKey,
      tone: tone,
      onSelected: () => widget.controller.setFlatFilter(filterKey),
    );
  }

  SpTone _toneForFlat(FlatPaymentStatus flat) {
    if (flat.isPaid && !flat.hasOlderDebt) return SpTone.success;
    if (flat.isPaid) return SpTone.danger;
    if (flat.daysOverdue > 0) return SpTone.danger;
    return SpTone.warning;
  }

  Widget _buildStatusIcon(BuildContext context, FlatPaymentStatus flat) {
    final tone = _toneForFlat(flat);
    final icon = flat.isPaid && !flat.hasOlderDebt
        ? Icons.check
        : (flat.isPaid || flat.daysOverdue > 0
              ? Icons.priority_high
              : Icons.schedule);
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: tone.tint(context),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: tone.accent(context), size: 17),
    );
  }

  Widget _buildStatusBadge(FlatPaymentStatus flat) {
    final tone = _toneForFlat(flat);
    final label = flat.isPaid && flat.hasOlderDebt
        ? 'ESKİ BORÇ VAR'
        : flat.isPaid
        ? (flat.amountDue == Decimal.zero
              ? 'BORÇ YOK'
              : 'ÖDENDİ (${flat.paidDateStr ?? "Banka"})')
        : (flat.daysOverdue > 0
              ? '${flat.daysOverdue} Gün Gecikti'
              : 'Ödeme Bekliyor');
    final icon = flat.isPaid && !flat.hasOlderDebt
        ? Icons.check_circle_outline
        : (flat.isPaid || flat.daysOverdue > 0
              ? Icons.warning_amber_rounded
              : Icons.schedule);

    return testId(
      'dues_status_badge_${flat.id}',
      SpStatusBadge(label: label, tone: tone, icon: icon),
    );
  }

  void _openStatement(BuildContext context, FlatPaymentStatus flat) {
    AppFullscreenPage.push<void>(
      context: context,
      builder: (_) => ResidentStatementPage(
        unitId: flat.id,
        subtitle: flat.flatDesc,
        staffView: true,
      ),
    );
  }

  /// A unit row or card opens the unit's statement.
  Widget _openable(BuildContext context, FlatPaymentStatus flat, Widget child) =>
      testId(
        'dues_flat_open_${flat.id}',
        InkWell(
          key: Key('dues_flat_open_${flat.id}'),
          onTap: () => _openStatement(context, flat),
          child: child,
        ),
      );

  Widget _buildAdvance(FlatPaymentStatus flat) => testId(
    'dues_advance_${flat.id}',
    SpStatusBadge(
      label: 'Avans ${formatTry(flat.advanceBalance)}',
      tone: SpTone.info,
    ),
  );

  /// Arrears from earlier periods, which the selected month's amount leaves out.
  Widget _buildOlderDebt(BuildContext context, FlatPaymentStatus flat) {
    final color = SpTone.danger.accent(context);
    return testId(
      'dues_older_debt_${flat.id}',
      TextButton.icon(
        key: Key('dues_older_debt_${flat.id}'),
        onPressed: () => _openStatement(context, flat),
        style: TextButton.styleFrom(
          foregroundColor: color,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          minimumSize: const Size(0, kMinTouchTarget),
        ),
        icon: const Icon(Icons.history, size: 14),
        label: Text(
          '+ ${formatTry(flat.olderDebt)} eski borç',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _buildRemindAction(BuildContext context, FlatPaymentStatus flat) {
    final currentOverdue = !flat.isPaid && flat.daysOverdue > 0;
    if (!currentOverdue && !flat.hasOlderDebt) return const SizedBox.shrink();
    return SpTonalButton(
      id: 'dues_remind_${flat.id}',
      tone: SpTone.warning,
      icon: Icons.send_outlined,
      iconSize: 14,
      iconSpacing: AppSpacing.xs,
      borderRadius: AppRadius.chip,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      label: AppStrings.reminderActionLabel,
      onPressed: () => _confirmAndSendReminder(context, flat),
    );
  }

  Future<void> _confirmAndSendReminder(
    BuildContext context,
    FlatPaymentStatus flat,
  ) async {
    if (_sendingReminderUnitIds.contains(flat.id)) return;
    final total = flat.amountDue + flat.olderDebt;
    final confirmed = await showSpConfirmDialog(
      context,
      title: AppStrings.singleReminderTitle,
      message: AppStrings.singleReminderConfirmMessage(
        unitLabel: flat.flatDesc,
        residentLabel: flat.residentLabel,
        formattedTotal: formatTry(total),
        channel: AppStrings.reminderChannelEmail,
      ),
      confirmLabel: AppStrings.reminderActionLabel,
      confirmKey: 'btn_confirm_remind_${flat.id}',
    );
    if (!confirmed || !context.mounted || _sendingReminderUnitIds.contains(flat.id)) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final repo = widget.reminderRepository ?? RepositoryRegistry.paymentsPhase3();
    setState(() => _sendingReminderUnitIds.add(flat.id));
    // Each role that owes overdue debt is reminded; a tenant's debt is never
    // chased from the owner.
    final debtors = flat.overdueDebtorTypes.isNotEmpty
        ? flat.overdueDebtorTypes
        : flat.collectableDueIds.isNotEmpty
        ? flat.collectableDueIds.keys.toList()
        : const ['OWNER'];
    try {
      final statuses = <String>[];
      for (final debtorType in debtors) {
        statuses.add(
          await repo.sendCollectionReminder(flat.id, debtorType: debtorType),
        );
      }
      final status = statuses.firstWhere(
        (s) => s != 'SENT' && s != 'ALREADY_SENT',
        orElse: () => statuses.contains('SENT') ? 'SENT' : 'ALREADY_SENT',
      );
      final (message, kind) = switch (status) {
        'SENT' => (
          AppStrings.reminderSentMessage(flat.flatDesc),
          ToastKind.success,
        ),
        'ALREADY_SENT' => (
          '${flat.flatDesc}: ${AppStrings.reminderAlreadySentToday}',
          ToastKind.info,
        ),
        _ => (
          AppStrings.reminderSendFailedMessage(flat.flatDesc, status),
          ToastKind.warning,
        ),
      };
      SpToast.showOn(messenger, message, kind);
    } catch (error) {
      SpToast.showOn(
        messenger,
        AppStrings.userErrorMessage(error),
        ToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _sendingReminderUnitIds.remove(flat.id));
    }
  }

  Widget _buildCollectAction(BuildContext context, FlatPaymentStatus flat) {
    if (flat.isPaid && !flat.hasOlderDebt) return const SizedBox.shrink();
    // With nothing left in the selected month, the money goes to the open debts.
    final olderOnly = flat.isPaid;
    return SpTonalButton(
      id: 'dues_collect_${flat.id}',
      tone: SpTone.success,
      icon: Icons.add,
      iconSize: 14,
      iconSpacing: AppSpacing.xs,
      borderRadius: AppRadius.chip,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      label: 'Tahsilat Gir',
      onPressed: () {
        PaymentTrackingActions.openRecordManualPayment(
          context,
          controller: widget.controller,
          initialUnitId: flat.id,
          initialRole: olderOnly && flat.overdueDebtorTypes.length == 1
              ? flat.overdueDebtorTypes.single
              : null,
          initialAmount: olderOnly ? flat.olderDebt : null,
          targetPeriod: olderOnly ? null : widget.controller.selectedDuesMonth,
          periodFlats: [flat],
          onSaved: () => widget.onChanged(),
        );
      },
    );
  }

  Widget _buildResidentModuleButton(
    BuildContext context,
    FlatPaymentStatus flat, {
    required bool compact,
  }) {
    void openModule() {
      widget.onOpenResidents?.call(unitId: flat.id);
    }

    if (compact) {
      return testId(
        'dues_flat_resident_module_${flat.id}',
        IconButton(
          key: Key('dues_flat_resident_module_${flat.id}'),
          tooltip: 'Sakinler & Malikler',
          onPressed: openModule,
          icon: Icon(
            Icons.person_search,
            size: 18,
            color: SpTone.info.accent(context),
          ),
        ),
      );
    }

    return testId(
      'dues_flat_resident_module_${flat.id}',
      TextButton(
        key: Key('dues_flat_resident_module_${flat.id}'),
        onPressed: openModule,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          minimumSize: const Size(0, kMinTouchTarget),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.person_search,
              size: 15,
              color: SpTone.info.accent(context),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Sakin Modülü',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.primaryText(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopTable(
    BuildContext context,
    List<FlatPaymentStatus> flats,
  ) {
    final headerStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: AppColors.textSecondary(context),
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4,
    );

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: AppColors.textSecondary(context).withValues(alpha: 0.06),
            child: Row(
              children: [
                const SizedBox(width: 44),
                Expanded(flex: 2, child: Text('DAİRE', style: headerStyle)),
                Expanded(flex: 3, child: Text('SAKİN', style: headerStyle)),
                Expanded(flex: 2, child: Text('DURUM', style: headerStyle)),
                SizedBox(
                  width: 100,
                  child: Text(
                    'TUTAR',
                    textAlign: TextAlign.right,
                    style: headerStyle,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  flex: 3,
                  child: Text(
                    'İŞLEMLER',
                    textAlign: TextAlign.right,
                    style: headerStyle,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.border(context)),
          for (var i = 0; i < flats.length; i++) ...[
            if (i > 0) Divider(height: 1, color: AppColors.border(context)),
            _buildDesktopFlatRow(context, flats[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildDesktopFlatRow(BuildContext context, FlatPaymentStatus flat) {
    return _openable(context, flat, Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          _buildStatusIcon(context, flat),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Text(
              flat.flatDesc,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              flat.residentLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildStatusBadge(flat),
                if (flat.hasOlderDebt) _buildOlderDebt(context, flat),
                if (flat.advanceBalance > Decimal.zero) _buildAdvance(flat),
              ],
            ),
          ),
          SizedBox(
            width: 100,
            child: Text(
              formatTry(flat.amountDue),
              textAlign: TextAlign.right,
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 13,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            flex: 3,
            child: Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.end,
                spacing: AppSpacing.xs,
                children: [
                  _buildRemindAction(context, flat),
                  _buildCollectAction(context, flat),
                  _buildResidentModuleButton(context, flat, compact: true),
                ],
              ),
            ),
          ),
        ],
      ),
    ));
  }

  Widget _buildMobileFlatCard(BuildContext context, FlatPaymentStatus flat) {
    final tone = _toneForFlat(flat);

    return _openable(context, flat, Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tone.accent(context).withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _buildStatusIcon(context, flat),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      flat.flatDesc,
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      flat.residentLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  formatTry(flat.amountDue),
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              _buildStatusBadge(flat),
              if (flat.hasOlderDebt) _buildOlderDebt(context, flat),
              if (flat.advanceBalance > Decimal.zero) _buildAdvance(flat),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.xs,
                children: [
                  _buildRemindAction(context, flat),
                  _buildCollectAction(context, flat),
                  _buildResidentModuleButton(context, flat, compact: false),
                ],
              ),
            ],
          ),
        ],
      ),
    ));
  }
}
