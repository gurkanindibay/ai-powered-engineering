import 'package:flutter/material.dart';

import '../components/app_fullscreen_page.dart';
import 'finance_hub_page.dart';

/// Opens the finance desk on one section without the desk's default tab.
Future<void> openFinanceHubSection(
  BuildContext context, {
  required FinanceSection section,
  bool accountant = false,
  VoidCallback? onReturn,
}) async {
  await AppFullscreenPage.push<void>(
    context: context,
    builder: (_) => FinanceHubPage(
      siteName: '',
      initialSection: section,
      accountant: accountant,
    ),
  );
  onReturn?.call();
}
