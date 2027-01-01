part of 'dues_flats_section.dart';

extension _DuesFlatsBatchRemind on _DuesFlatsSectionState {
  Widget? _bulkRemindButton(BuildContext context, String currentFilter) {
    if (currentFilter != 'OVERDUE') return null;
    return SpTonalButton(
      id: 'dues_bulk_remind',
      tone: SpTone.warning,
      icon: Icons.send_outlined,
      iconSize: 16,
      label: _sendingBatch ? 'Gönderiliyor...' : 'Toplu Hatırlat',
      onPressed: _sendingBatch ? null : _sendOverdueBatchReminders,
    );
  }

  Future<void> _sendOverdueBatchReminders() async {
    if (_sendingBatch) return;
    _updateBatchState(() => _sendingBatch = true);
    try {
      final report = await widget.controller.fetchDebtAgingReport();
      if (!mounted) return;
      final overdue = report.brackets
          .where((b) => overduePrincipal(b) > Decimal.zero)
          .toList(growable: false);
      if (overdue.isEmpty) {
        SpToast.info(context, 'Gecikmiş borcu olan daire bulunmuyor.');
        return;
      }
      await runBatchPaymentReminders(
        context,
        brackets: overdue,
        repository:
            widget.reminderRepository ?? RepositoryRegistry.paymentsPhase3(),
        onRemindersSent: () {
          widget.onChanged();
          _loadBalances();
        },
      );
    } catch (error) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) _updateBatchState(() => _sendingBatch = false);
    }
  }

  Future<void> _confirmAndSendReminder(
    BuildContext context,
    FlatPaymentStatus flat,
  ) async {
    if (_sendingReminderUnitIds.contains(flat.id)) return;
    _sendingReminderUnitIds.add(flat.id);
    try {
      final sent = await confirmAndSendFlatReminder(
        context,
        flat,
        widget.reminderRepository,
      );
      if (sent) await _loadBalances();
    } finally {
      if (mounted) {
        _updateBatchState(() => _sendingReminderUnitIds.remove(flat.id));
      }
    }
  }
}
