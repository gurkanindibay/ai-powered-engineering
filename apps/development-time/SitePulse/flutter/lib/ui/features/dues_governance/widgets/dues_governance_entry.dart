import 'package:flutter/material.dart';
import 'package:sitepulse/testing/test_id.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../views/accrual_corrections_page.dart';
import '../views/accrual_settings_page.dart';

/// Shared navigation entry points into accrual settings and corrections.
class DuesGovernanceEntry {
  const DuesGovernanceEntry._();

  static const String settingsMenuValue = 'accrual_settings';
  static const String correctionsMenuValue = 'accrual_corrections';

  static void openSettings(
    BuildContext context, {
    required String? siteId,
    required String siteName,
  }) {
    AppFullscreenPage.push<void>(
      context: context,
      builder: (_) => AccrualSettingsPage(siteId: siteId, siteName: siteName),
    );
  }

  static void openCorrections(
    BuildContext context, {
    required String? siteId,
    required String siteName,
  }) {
    AppFullscreenPage.push<void>(
      context: context,
      builder: (_) => AccrualCorrectionsPage(
        siteId: siteId,
        siteName: siteName,
        canBulkTariff: true,
      ),
    );
  }

  static List<Widget> periodHeaderActions(
    BuildContext context, {
    required String? siteId,
    required String siteName,
  }) => [
    testId(
      'btn_open_accrual_settings',
      IconButton(
        key: const Key('btn_open_accrual_settings'),
        tooltip: 'Tahakkuk ve Paylaştırma Ayarları',
        icon: const Icon(Icons.tune_outlined),
        onPressed: () =>
            openSettings(context, siteId: siteId, siteName: siteName),
      ),
    ),
    testId(
      'btn_open_accrual_corrections',
      IconButton(
        key: const Key('btn_open_accrual_corrections'),
        tooltip: 'Tahakkuk Düzeltmeleri',
        icon: const Icon(Icons.published_with_changes_outlined),
        onPressed: () =>
            openCorrections(context, siteId: siteId, siteName: siteName),
      ),
    ),
  ];

  static List<PopupMenuEntry<String>> menuItems(BuildContext context) => [
    PopupMenuItem(
      value: settingsMenuValue,
      child: testId(
        'menu_item_accrual_settings',
        Row(
          children: [
            Icon(
              Icons.tune_outlined,
              size: 16,
              color: SpTone.info.accent(context),
            ),
            const SizedBox(width: AppSpacing.sm),
            const Text('Tahakkuk ve Paylaştırma Ayarları'),
          ],
        ),
      ),
    ),
    PopupMenuItem(
      value: correctionsMenuValue,
      child: testId(
        'menu_item_accrual_corrections',
        Row(
          children: [
            Icon(
              Icons.published_with_changes_outlined,
              size: 16,
              color: SpTone.accent.accent(context),
            ),
            const SizedBox(width: AppSpacing.sm),
            const Text('Tahakkuk Düzeltmeleri'),
          ],
        ),
      ),
    ),
  ];

  static bool handleMenuAction(
    BuildContext context,
    String value, {
    required String? siteId,
    required String siteName,
  }) {
    if (value == settingsMenuValue) {
      openSettings(context, siteId: siteId, siteName: siteName);
      return true;
    }
    if (value == correctionsMenuValue) {
      openCorrections(context, siteId: siteId, siteName: siteName);
      return true;
    }
    return false;
  }
}
