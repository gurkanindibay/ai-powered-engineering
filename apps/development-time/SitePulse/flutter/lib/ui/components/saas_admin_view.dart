import 'package:sitepulse/l10n/handoff_strings.dart';
import 'package:sitepulse/repository_registry.dart';
import '../features/finance_operations/bank_workflows.dart';
import '../features/finance_operations/company_workflow.dart';
import '../features/finance_operations/finance_workflow.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_page_header.dart';
import '../../testing/test_id.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../navigation/sub_view.dart';
import '../../l10n/app_strings.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../dashboard/dashboard_controller.dart';
import 'package:decimal/decimal.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'saas_site_directory.dart';
import 'app_fullscreen_page.dart';
import 'security_center_page.dart';

class SaasAdminView extends StatelessWidget {
  final DashboardController controller;
  final FutureOr<void> Function() onAddSiteTap;
  final FutureOr<void> Function(TenantSiteItem site)? onEditSiteTap;
  final void Function(TenantSiteItem site)? onDeleteSiteTap;
  final void Function(TenantSiteItem site)? onResetPasswordTap;

  /// The Sites tab: only the site directory, without the platform overview.
  final bool directoryOnly;

  const SaasAdminView({
    super.key,
    this.directoryOnly = false,
    required this.controller,
    required this.onAddSiteTap,
    this.onEditSiteTap,
    this.onDeleteSiteTap,
    this.onResetPasswordTap,
  });

  @override
  Widget build(BuildContext context) {
    final sites = controller.saasSites;
    // Live platform metrics; before the stats call lands, derive from the loaded site list.
    final stats = controller.saasStats;
    final siteCount = stats?.totalSites ?? sites.length;
    final totalUnits = stats?.totalUnits ?? sites.fold<int>(0, (sum, s) => sum + s.totalUnits);
    final activeSites = stats?.activeSites ?? sites.where((s) => s.siteStatus == TenantSiteStatus.active).length;
    final monthlyVolume = stats?.monthlyCollectionVolume ??
        sites.fold<Decimal>(Decimal.zero, (sum, s) => sum + s.monthlyCollectionVolume);
    final collected = stats?.collectedAmount ??
        sites.fold<Decimal>(Decimal.zero, (sum, s) => sum + s.collectedAmount);
    final overdue = stats?.overdueAmount ??
        sites.fold<Decimal>(Decimal.zero, (sum, s) => sum + s.overdueAmount);
    final collectionRate = collectionRateLabel(collected, monthlyVolume);
    // Not part of the server stats: counts the loaded list only, and is labelled so.
    final attentionCount =
        sites.where((s) => siteWarnings(s).isNotEmpty).length;
    final isDark = AppColors.isDark(context);
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.phone;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SpPageHeader(
          title: directoryOnly ? 'Siteler' : 'Platform Yönetimi',
          icon: Icons.domain_outlined,
        ),
        const SizedBox(height: AppSpacing.md),
        if (!directoryOnly) ...[
        if (sites.any((s) => s.adminCredential?.temporaryPasswordExpired ?? false)) ...[
          testId(
            'saas_waiting_list',
            Card(
              key: const Key('saas_waiting_list'),
              margin: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.xs,
                    ),
                    child: Text(
                      'Yapılması gerekenler (${sites.where((s) => s.adminCredential?.temporaryPasswordExpired ?? false).length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  for (final site in sites)
                    if (site.adminCredential?.temporaryPasswordExpired ?? false)
                      testId(
                        'saas_waiting_expired_${site.id}',
                        ListTile(
                          key: Key('saas_waiting_expired_${site.id}'),
                          title: Text(site.name),
                          subtitle: const Text(
                            'Yönetici şifresinin süresi doldu',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: onResetPasswordTap == null
                              ? null
                              : () => onResetPasswordTap!(site),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
        financeActions([
          SubViewPage(
            path: 'companies',
            nested: true,
            open: () => showCompanies(
              context,
              RepositoryRegistry.financeOperations(),
              sites,
              view: SubViewScope.maybeOf(context),
            ),
            builder: (context, open) => financeAction(
              'finance_ops_companies', 'Yönetim şirketleri', open),
          ),
          financeAction('finance_ops_kuveyt_config', 'Kuveyt Türk entegrasyonu', () =>
            showBankConfiguration(context, RepositoryRegistry.financeOperations())),
        ]),

        const SizedBox(height: AppSpacing.lg),
        if (compact) _directorySection(context, sites),
        // 1. SaaS Global Metrics Header Card
        Container(
          decoration: BoxDecoration(
            color: isDark ? null : AppColors.lightSurface,
            gradient: isDark
                ? const LinearGradient(
                    colors: [Color(0xFF1E1B4B), AppColors.lightTextPrimary],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isDark ? AppColors.accentCyan.withValues(alpha: 0.4) : AppColors.lightBorder,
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
              // A Wrap, so the role badge moves to its own line on narrow phones.
              SizedBox(width: double.infinity, child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Text(
                    'SitePulse Çok Siteli Platform',
                    style: TextStyle(
                      color: AppColors.primaryText(context),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.accentCyan.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      AppStrings.platformAdmin,
                      style: TextStyle(
                        color: AppColors.primaryText(context),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              )),
              const SizedBox(height: 12),
              Text(
                'Sistem Geneli Yönetilen Siteler',
                style: TextStyle(color: AppColors.textSecondary(context), fontSize: 13),
              ),
              const SizedBox(height: 4),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Text(
                    '$siteCount',
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 34,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Aktif Site / Kompleks',
                    style: TextStyle(color: AppColors.textSecondary(context), fontSize: 14),
                  ),
                ]),
              const SizedBox(height: 16),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  SpMetricValue(label: 'Toplam Bağımsız Bölüm', value: '$totalUnits Daire'),
                  SpMetricValue(label: 'Toplam Tahakkuk Hacmi', value: formatTry(monthlyVolume), tone: SpTone.success),
                  SpMetricValue(label: 'Toplam Tahsilat', value: formatTry(collected), tone: SpTone.success),
                  testId(
                    'saas_overdue_kpi',
                    InkWell(
                      key: const Key('saas_overdue_kpi'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _openOverdueSites(context, sites),
                      child: SpMetricValue(
                        label: 'Gecikmiş Alacak',
                        value: formatTry(overdue),
                        tone: overdue > Decimal.zero
                            ? SpTone.danger
                            : SpTone.neutral,
                      ),
                    ),
                  ),
                  SpMetricValue(label: 'Tahsilat Oranı', value: collectionRate),
                  SpMetricValue(label: 'Aktif Site', value: '$activeSites / $siteCount', tone: SpTone.info),
                  SpMetricValue(
                    label: 'Dikkat gerektiren site',
                    value: '$attentionCount',
                    tone: attentionCount > 0 ? SpTone.danger : SpTone.neutral,
                  ),
                ]),
              const SizedBox(height: 8),
              Text(
                'Tutarlar tüm dönemlerin ana para toplamıdır; iptal edilen tahakkuklar dahil değildir.',
                style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),
        ],

        if (directoryOnly || !compact) _directorySection(context, sites),
      ],
    );
  }

  Widget _directorySection(BuildContext context, List<TenantSiteItem> sites) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // 2. Siteler Listesi Header & "+ Yeni Site" Action
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text(
            'Kayıtlı Siteler & Yöneticiler',
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          )),
          Flexible(child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 4, children: [
              IconButton(
                tooltip: 'Siteleri Yenile',
                icon: Icon(Icons.refresh, size: 20, color: AppColors.accentCyan),
                onPressed: () => controller.fetchSaasSites(),
              ),
              const SizedBox(width: 6),
              SubViewPage(
                path: 'sites/new',
                open: () async => await onAddSiteTap(),
                builder: (context, open) => testId('btn_open_add_site', ElevatedButton.icon(
                onPressed: open,
                icon: const Icon(Icons.add_business, size: 16),
                label: const Text('Yeni Site Kaydet', style: TextStyle(fontSize: 12)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              )),
              ),
            ])),
        ],
      ),

      const SizedBox(height: 12),

      if (sites.isEmpty)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Center(
            child: Column(
              children: [
                Icon(Icons.domain_disabled, size: 44, color: AppColors.textSecondary(context)),
                const SizedBox(height: 12),
                Text(
                  'Kayıtlı Site Bulunamadı',
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Sisteme yeni bir site eklemek için "Yeni Site Kaydet" butonuna tıklayınız.',
                  style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        )
      else
        SaasSiteDirectory(sites: sites, itemBuilder: _buildTenantSiteCard),
    ],
  );

  Future<void> _openOverdueSites(
    BuildContext context,
    List<TenantSiteItem> sites,
  ) async {
    final overdue = sites
        .where((site) => site.overdueAmount > Decimal.zero)
        .toList()
      ..sort((a, b) => b.overdueAmount.compareTo(a.overdueAmount));
    final total = overdue.fold<Decimal>(
      Decimal.zero,
      (sum, site) => sum + site.overdueAmount,
    );
    await AppFullscreenPage.push<void>(
      context: context,
      builder: (_) => AppFullscreenPage(
        title: 'Gecikmiş Alacak',
        subtitle: '${overdue.length} site · ${formatTry(total)}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (overdue.isEmpty)
              const Text('Gecikmiş alacağı olan site yok.')
            else
              for (final site in overdue)
                testId(
                  'saas_overdue_site_${site.id}',
                  ListTile(
                    key: Key('saas_overdue_site_${site.id}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(site.name),
                    subtitle: Text('${site.totalUnits} daire'),
                    trailing: Text(
                      'Açık alacak: ${formatTry(site.overdueAmount)}',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onTap: () => _openDetail(context, site),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  void _openDetail(BuildContext context, TenantSiteItem site) => showSiteDetail(
        context,
        site,
        onEdit: onEditSiteTap,
        onResetPassword: onResetPasswordTap,
      );

  Widget _buildTenantSiteCard(BuildContext context, TenantSiteItem site) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Pointer shortcut only; assistive technology uses the "Detay" button.
      excludeFromSemantics: true,
      onTap: () => _openDetail(context, site),
      child: Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 520 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.3;
              final identity = Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.domain,
                        color: AppColors.accentCyan, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        testId('site_card_name_${site.id}', Text(
                          site.name,
                          style: TextStyle(
                            color: AppColors.textPrimary(context),
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        )),
                        Text(
                          [if (site.city.isNotEmpty) site.city, '${site.totalUnits} Daire'].join(' • '),
                          style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              );
              final planBadge = Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.accentGreen.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  TenantPlanType.labelFor(site.planType),
                  style: TextStyle(
                    color: AppColors.successText(context),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              );
              return compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        identity,
                        const SizedBox(height: AppSpacing.xs),
                        Align(
                          alignment: Alignment.centerRight,
                          child: planBadge,
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: identity),
                        const SizedBox(width: AppSpacing.sm),
                        planBadge,
                      ],
                    );
            },
          ),
          if (siteWarnings(site).isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            testId('site_card_health_${site.id}', siteWarningBadges(site)),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.card(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    // On a phone the contact line goes under the name and wraps.
                    final narrow = constraints.maxWidth < 420;
                    final manager = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Site Yöneticisi',
                            style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
                          ),
                          const SizedBox(height: 2),
                          if (site.adminName.isEmpty)
                            const SpStatusBadge(label: AppStrings.unassigned, tone: SpTone.warning)
                          else
                            Text(
                              site.adminName,
                              style: TextStyle(
                                color: AppColors.textPrimary(context),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          if (site.adminCredential case final credential?) ...[
                            const SizedBox(height: 4),
                            testId('site_manager_status_${site.id}', SpStatusBadge(
                              label: credential.temporaryPasswordExpired
                                  ? 'Süresi doldu'
                                  : credential.mustChangePassword ? 'İlk giriş bekliyor' : 'Aktif',
                              tone: credential.temporaryPasswordExpired
                                  ? SpTone.danger
                                  : credential.mustChangePassword ? SpTone.warning : SpTone.success,
                            )),
                            if (credential.temporaryPasswordExpiresAt case final expiresAt?)
                              Text(
                                HandoffStrings.temporaryPasswordValidUntil(expiresAt),
                                style: TextStyle(
                                  color: AppColors.textSecondary(context),
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ],
                      );
                    final contact = testId('site_card_contact_${site.id}', SelectableText(
                      [site.adminPhone, site.adminEmail]
                          .where((v) => v.isNotEmpty)
                          .join(' • '),
                      key: Key('site_card_contact_${site.id}'),
                      style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
                      textAlign: narrow ? TextAlign.start : TextAlign.end,
                    ));
                    return narrow
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [manager, const SizedBox(height: 4), contact],
                          )
                        : Row(
                            children: [
                              Expanded(child: manager),
                              const SizedBox(width: 8),
                              Flexible(child: contact),
                            ],
                          );
                  },
                ),
                const SizedBox(height: 10),
                testId('site_card_finance_${site.id}', Text(
                  site.monthlyCollectionVolume == Decimal.zero &&
                          site.collectedAmount == Decimal.zero &&
                          site.overdueAmount == Decimal.zero
                      ? 'Henüz tahakkuk yok'
                      : 'Tahakkuk ${formatTry(site.monthlyCollectionVolume)} • Tahsilat ${formatTry(site.collectedAmount)} • Gecikmiş ${formatTry(site.overdueAmount)}',
                  style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
                )),
                const SizedBox(height: 10),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    testId('btn_site_detail_${site.id}', TextButton(
                      key: Key('btn_site_detail_${site.id}'),
                      onPressed: () => _openDetail(context, site),
                      child: const Text('Detay'),
                    )),
                    testId(
                      'btn_site_audit_${site.id}',
                      TextButton(
                        key: Key('btn_site_audit_${site.id}'),
                        onPressed: () => AppFullscreenPage.push<void>(
                          context: context,
                          builder: (_) => SecurityCenterPage(
                            session: controller.userSession,
                            initialSiteId: site.id,
                            initialSiteName: site.name,
                          ),
                        ),
                        child: const Text('Denetim kayıtları'),
                      ),
                    ),
                    if (onEditSiteTap != null) ...[
                      SubViewPage(
                        path: 'sites/${site.id}/edit',
                        open: () async => await onEditSiteTap!(site),
                        builder: (context, open) => testId('btn_edit_site_${site.id}', InkWell(
                        key: Key('btn_edit_site_${site.id}'),
                        onTap: open,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: kMinTouchTarget),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.accentGreen.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.accentGreen.withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(SpIcons.edit, size: 13, color: AppColors.accentGreen),
                              SizedBox(width: 4),
                              Text(
                                'Düzenle',
                                style: TextStyle(
                                  color: AppColors.successText(context),
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (onResetPasswordTap != null)
                      testId('btn_reset_admin_password_${site.id}', Tooltip(
                        message: site.adminName.isEmpty
                            ? 'Bu siteye atanmış yönetici yok.'
                            : '',
                        // Swallow taps so a disabled button never opens the card.
                        child: GestureDetector(
                          excludeFromSemantics: true,
                          onTap: () {},
                          child: InkWell(
                        onTap: site.adminName.isEmpty
                            ? null
                            : () => onResetPasswordTap!(site),
                        borderRadius: BorderRadius.circular(8),
                        child: Opacity(
                          opacity: site.adminName.isEmpty ? 0.45 : 1,
                          child: Container(
                          constraints: const BoxConstraints(minHeight: kMinTouchTarget),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.accentCyan.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.accentCyan.withValues(alpha: 0.4)),
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 160),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(SpIcons.accessKey, size: 13, color: AppColors.accentCyan),
                              SizedBox(width: 4),
                              Flexible(child: Text(
                                'Şifre Yenile',
                                style: TextStyle(
                                  color: AppColors.primaryText(context),
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )),
                            ],
                          ),
                          ),
                        ),
                      ))))),
                    if (onDeleteSiteTap != null) ...[
                      const SizedBox(width: 8),
                      if (!site.hasActions)
                        testId('btn_delete_site_${site.id}', InkWell(
                          onTap: () => onDeleteSiteTap!(site),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: kMinTouchTarget),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(SpIcons.delete, size: 13, color: AppColors.accentRed),
                                SizedBox(width: 4),
                                Text(AppStrings.delete, style: TextStyle(color: AppColors.dangerText(context), fontSize: 12, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ))
                      else
                        testId('site_delete_locked_${site.id}', Tooltip(
                          message: 'Bu siteye ait aktif daire veya işlem kaydı bulunduğundan silinemez.',
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                            decoration: BoxDecoration(
                              color: AppColors.surface(context),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.border(context)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.lock_outline, size: 12, color: AppColors.textSecondary(context)),
                                const SizedBox(width: 4),
                                Text('İşlemli', style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12)),
                              ],
                            ),
                          ),
                        )),
                    ],
                  ]),
              ],
            ),
          ),
        ],
      ),
    ));
  }
}
