import 'package:flutter/material.dart';

import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/repositories/opening_balance_repository.dart';

import '../../../../testing/test_id.dart';
import '../views/opening_balances_page.dart';

/// The "Açılış bakiyeleri" setup step, shown until the balances are confirmed.
class OpeningSetupTile extends StatefulWidget {
  const OpeningSetupTile({super.key, this.repository, this.onClosed});

  final OpeningBalanceRepository? repository;

  /// Called after the page closes: the balances may have created debts.
  final VoidCallback? onClosed;

  @override
  State<OpeningSetupTile> createState() => _OpeningSetupTileState();
}

class _OpeningSetupTileState extends State<OpeningSetupTile> {
  bool _pending = false;

  OpeningBalanceRepository? get _repository =>
      widget.repository ?? RepositoryRegistry.openingBalancesOrNull();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repository = _repository;
    if (repository == null) return;
    try {
      final data = await repository.load();
      if (mounted) setState(() => _pending = !data.confirmed);
    } catch (e, stack) {
      // The step is optional; the finance desk still reaches the page.
      AppLogger.warn(
        'Opening balance setup step unavailable',
        error: e,
        stackTrace: stack,
      );
    }
  }

  Future<void> _open() async {
    await OpeningBalancesPage.open(context, canManage: true);
    if (!mounted) return;
    widget.onClosed?.call();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!_pending) return const SizedBox.shrink();
    return testId(
      'setup_step_opening_balances',
      ListTile(
        key: const Key('setup_step_opening_balances'),
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: const Icon(Icons.account_balance_wallet_outlined),
        title: const Text('Açılış bakiyeleri'),
        subtitle: const Text(
          'Siteniz yıl ortasında başlıyorsa, ilk tahakkuktan önce girin.',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: _open,
      ),
    );
  }
}
