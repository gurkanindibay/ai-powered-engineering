import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';

import '../../../testing/test_id.dart';
import '../app_fullscreen_page.dart';
import '../../payments/finance_hub_page.dart';

/// A button that opens one section of the finance desk for the viewer's role.
class FinanceDeskLink extends StatelessWidget {
  const FinanceDeskLink.ledger({super.key, required this.role})
    : section = FinanceSection.ledger,
      id = 'finance_desk_ledger_link',
      label = 'Ara hesap raporu (KMK 35) ve bütçe';

  const FinanceDeskLink.assembly({super.key, required this.role})
    : section = FinanceSection.assembly,
      id = 'finance_desk_assembly_link',
      label = 'Karar defteri';

  final UserRole role;
  final FinanceSection section;
  final String id;
  final String label;

  @override
  Widget build(BuildContext context) => testId(
    id,
    TextButton.icon(
      key: Key(id),
      icon: const Icon(Icons.open_in_new),
      label: Text(label),
      onPressed: () => AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => FinanceHubPage(
          siteName: '',
          initialSection: section,
          accountant: role == UserRole.accountant,
          readOnly: role == UserRole.auditor,
        ),
      ),
    ),
  );
}
