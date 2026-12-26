import 'package:flutter/material.dart';

import 'package:sitepulse/repository_registry.dart';

import '../../../../testing/test_id.dart';
import '../views/opening_balances_page.dart';

/// The finance desk's way back to the opening balances; read-only for the
/// auditor and accountant.
class OpeningDeskLink extends StatelessWidget {
  const OpeningDeskLink({
    super.key,
    required this.canManage,
    required this.onClosed,
  });

  final bool canManage;
  final VoidCallback onClosed;

  @override
  Widget build(BuildContext context) {
    if (RepositoryRegistry.openingBalancesOrNull() == null) {
      return const SizedBox.shrink();
    }
    return testId(
      'finance_opening_balances',
      TextButton.icon(
        key: const Key('finance_opening_balances'),
        icon: const Icon(Icons.account_balance_wallet_outlined),
        label: const Text('Açılış bakiyeleri'),
        onPressed: () async {
          await OpeningBalancesPage.open(context, canManage: canManage);
          if (context.mounted) onClosed();
        },
      ),
    );
  }
}
