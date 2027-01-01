part of 'finance_hub_page.dart';

extension on FinanceSection {
  String get label => switch (this) {
    FinanceSection.expenses => 'Giderler',
    FinanceSection.ledger => 'Defter',
    FinanceSection.collections => 'Tahsilat',
    FinanceSection.requests => 'Talepler',
    FinanceSection.corrections => 'Düzeltmeler',
    FinanceSection.assembly => 'Karar defteri',
    FinanceSection.analytics => 'Analiz',
    FinanceSection.kvkk => 'KVKK',
    FinanceSection.operations => 'Finans işlemleri',
  };
}

extension _FinanceHubRefresh on _FinanceHubViewState {
  void _refresh() {
    _updateWaitingState(() => _reload++);
    _loadWaiting();
  }
}

extension _FinanceHubWaitingCounts on _FinanceHubViewState {
  Future<void> _loadWaiting() async {
    try {
      final rows = await _repo.waitingApprovals();
      if (!mounted) return;
      _updateWaitingState(() {
        _waiting = {for (final row in rows) row.queue: row.count};
      });
    } catch (_) {
      // The tabs still work when the queue counts cannot be read.
    }
  }

  int _waitingCount(FinanceSection section) => switch (section) {
    FinanceSection.expenses => _waiting['EXPENSE_INVOICES'] ?? 0,
    FinanceSection.collections =>
      (_waiting['ADJUSTMENTS'] ?? 0) + (_waiting['PAYMENT_PLANS'] ?? 0),
    FinanceSection.requests =>
      (_waiting['PERIOD_REOPENS'] ?? 0) +
          (_waiting['VIRMAN_REQUESTS'] ?? 0) +
          (_waiting['DISPUTES'] ?? 0),
    FinanceSection.corrections => _waiting['CORRECTIONS'] ?? 0,
    FinanceSection.operations =>
      (_waiting['SELLER_PAYS_OVERRIDES'] ?? 0) +
          (_waiting['ADVANCE_EXIT_SETTLEMENTS'] ?? 0) +
          (_waiting['PAYMENT_REASSIGNMENTS'] ?? 0),
    _ => 0,
  };
}
