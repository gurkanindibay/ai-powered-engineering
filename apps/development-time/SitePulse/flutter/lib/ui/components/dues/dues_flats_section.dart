import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/ui/design_system/sp_icons.dart';

import '../../../domain/models/dues_models.dart';
import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../dashboard/dashboard_controller.dart';
import '../../design_system/money_formatter.dart';
import '../../design_system/sp_guidance_card.dart';
import '../../design_system/sp_semantics.dart';
import '../../design_system/sp_tone.dart';
import '../../residents/owners_residents_module_page.dart';
import '../../theme/app_theme.dart';
import '../app_fullscreen_page.dart';
import '../payment_tracking_page.dart';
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

  const DuesFlatsSection({
    super.key,
    required this.controller,
    required this.flats,
    required this.searchController,
    required this.query,
    required this.onQueryChanged,
    required this.onChanged,
  });

  @override
  State<DuesFlatsSection> createState() => _DuesFlatsSectionState();
}

class _DuesFlatsSectionState extends State<DuesFlatsSection> {
  @override
  Widget build(BuildContext context) {
    final flats = widget.flats;
    final currentFilter = widget.controller.flatFilter;
    final totalCount = widget.controller.currentMonthFlats.length;
    final paidCount = widget.controller.currentMonthSummary.paidUnitsCount;
    final overdueCount =
        widget.controller.currentMonthSummary.overdueUnitsCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Referral Button to Owners & Residents Module
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: testId(
            'dues_to_residents_module_btn',
            InkWell(
              key: const Key('dues_to_residents_module_btn'),
              onTap: () {
                AppFullscreenPage.push(
                  context: context,
                  builder: (_) =>
                      OwnersResidentsModulePage(controller: widget.controller),
                );
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accentCyan.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.accentCyan.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.people_alt_outlined,
                      size: 16,
                      color: AppColors.accentCyan,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Kat Malikleri & Sakinler Yönetim Modülü',
                        style: TextStyle(
                          color: AppColors.primaryText(context),
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_ios,
                      size: 12,
                      color: AppColors.accentCyan,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Filter chips wrap before the search field.
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            _buildFilterChip('Tümü ($totalCount)', 'ALL', currentFilter),
            const SizedBox(width: 6),
            _buildFilterChip('Ödeyen ($paidCount)', 'PAID', currentFilter),
            const SizedBox(width: 6),
            _buildFilterChip(
              'Geciken ($overdueCount)',
              'OVERDUE',
              currentFilter,
            ),
          ],
        ),

        const SizedBox(height: 10),

        // Search Input
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: TextFormField(
            textInputAction: TextInputAction.search,
            controller: widget.searchController,
            onChanged: (val) => widget.onQueryChanged(val),
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 13,
            ),
            decoration: InputDecoration(
              labelText: 'Aidat kaydı ara',
              floatingLabelBehavior: FloatingLabelBehavior.always,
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
        ),

        const SizedBox(height: 12),

        // Flats List
        if (flats.isEmpty)
          _buildZeroDataGuidanceCard(
            context,
            widget.controller.selectedDuesMonth,
          )
        else
          ...flats.map((flat) => _buildFlatStatusCard(flat)),
      ],
    );
  }

  Widget _buildZeroDataGuidanceCard(
    BuildContext context,
    String selectedMonth,
  ) {
    final hasNoPeriods = widget.controller.availableDuesMonths.isEmpty;
    final hasNoFlats = widget.controller.flatsList.isEmpty;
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
  ) {
    final isSelected = currentFilter == filterKey;
    return testId(
      'dues_filter_$filterKey',
      selectableSemantics(
        selected: isSelected,
        child: InkWell(
          onTap: () => widget.controller.setFlatFilter(filterKey),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primaryFill
                  : AppColors.surface(context),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isSelected
                    ? AppColors.primaryFill
                    : AppColors.border(context),
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: isSelected
                    ? Colors.white
                    : AppColors.textPrimary(context),
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFlatStatusCard(FlatPaymentStatus flat) {
    final isDark = AppColors.isDark(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: flat.isPaid
              ? AppColors.accentGreen.withValues(alpha: 0.3)
              : AppColors.accentRed.withValues(alpha: 0.3),
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        runAlignment: WrapAlignment.spaceBetween,
        runSpacing: AppSpacing.xs,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 4,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: flat.isPaid
                      ? AppColors.accentGreen.withValues(alpha: 0.15)
                      : AppColors.accentRed.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  flat.isPaid ? Icons.check : Icons.priority_high,
                  color: flat.isPaid
                      ? AppColors.accentGreen
                      : AppColors.accentRed,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Column(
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
                    flat.residentName,
                    style: TextStyle(
                      color: AppColors.textSecondary(context),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatTry(flat.amountDue),
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: flat.isPaid
                      ? AppColors.accentGreen.withValues(alpha: 0.15)
                      : AppColors.accentRed.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: testId(
                  'dues_status_badge_${flat.id}',
                  Text(
                    flat.isPaid
                        ? (flat.amountDue == Decimal.zero
                              ? 'BORÇ YOK'
                              : 'ÖDENDİ (${flat.paidDateStr ?? "Banka"})')
                        : '${flat.daysOverdue} Gün Gecikti',
                    style: TextStyle(
                      color: flat.isPaid
                          ? AppColors.successText(context)
                          : AppColors.dangerText(context),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              if (!flat.isPaid) ...[
                buttonSemantics(
                  child: InkWell(
                    onTap: () {
                      PaymentTrackingPage.openRecordManualPayment(
                        context,
                        controller: widget.controller,
                        initialUnitId: flat.id,
                        onSaved: () => widget.onChanged(),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      margin: const EdgeInsets.only(bottom: 4),
                      decoration: BoxDecoration(
                        color: AppColors.accentGreen.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.xs,
                        children: [
                          Icon(
                            Icons.add,
                            size: 12,
                            color: AppColors.accentGreen,
                          ),
                          SizedBox(width: 2),
                          Text(
                            'Tahsilat Gir',
                            style: TextStyle(
                              color: AppColors.successText(context),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              testId(
                'dues_flat_resident_module_${flat.id}',
                InkWell(
                  key: Key('dues_flat_resident_module_${flat.id}'),
                  onTap: () {
                    AppFullscreenPage.push(
                      context: context,
                      builder: (_) => OwnersResidentsModulePage(
                        controller: widget.controller,
                        initialUnitId: flat.id,
                      ),
                    );
                  },
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.xs,
                    children: [
                      Icon(
                        Icons.person_search,
                        size: 12,
                        color: AppColors.accentCyan,
                      ),
                      SizedBox(width: 2),
                      Text(
                        'Sakin Modülü →',
                        style: TextStyle(
                          color: AppColors.primaryText(context),
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
