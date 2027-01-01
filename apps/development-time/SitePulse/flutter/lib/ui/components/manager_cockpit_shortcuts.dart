part of 'manager_cockpit_view.dart';

extension _ManagerHomeShortcuts on ManagerCockpitView {
  Widget _buildHomeShortcuts(BuildContext context) {
    final remindersEnabled = controller.userSession.hasPermission(
      'FINANCE_MANAGE',
    );
    final collectEnabled = controller.userSession.hasPermission(
      'PAYMENT_RECORD_MANUAL',
    );
    final shortcuts = <Widget>[
      if (remindersEnabled)
        testId(
          'home_shortcut_bulk_reminder',
          OutlinedButton.icon(
            key: const Key('home_shortcut_bulk_reminder'),
            onPressed: () => _sendBulkReminders(context),
            icon: const Icon(Icons.send_outlined, size: 16),
            label: const Text('Toplu Hatırlat'),
          ),
        ),
      if (collectEnabled)
        testId(
          'home_shortcut_collect',
          OutlinedButton.icon(
            key: const Key('home_shortcut_collect'),
            onPressed: () => PaymentTrackingActions.openRecordManualPayment(
              context,
              controller: controller,
              onSaved: () => controller.fetchSiteManagerOverview(
                siteId: controller.currentManagedSite?.id,
                period: controller.selectedDuesMonth,
                includeAncillaryData: false,
              ),
            ),
            icon: const Icon(Icons.payments_outlined, size: 16),
            label: const Text('Tahsilat gir'),
          ),
        ),
      testId(
        'home_shortcut_capital',
        OutlinedButton.icon(
          key: const Key('home_shortcut_capital'),
          onPressed: () => AppFullscreenPage.push<void>(
            context: context,
            builder: (_) => AppFullscreenPage(
              title: 'Demirbaş & Yatırım',
              child: CapitalProjectsView(controller: controller),
            ),
          ),
          icon: const Icon(Icons.account_balance_outlined, size: 16),
          label: const Text('Demirbaş & Yatırım'),
        ),
      ),
      if (onCreateAnnouncementTap != null)
        testId(
          'home_shortcut_announcement',
          OutlinedButton.icon(
            key: const Key('home_shortcut_announcement'),
            onPressed: onCreateAnnouncementTap,
            icon: const Icon(Icons.campaign_outlined, size: 16),
            label: const Text('Duyuru'),
          ),
        ),
    ];
    if (shortcuts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: shortcuts,
      ),
    );
  }

  Future<void> _sendBulkReminders(BuildContext context) async {
    try {
      final report = await controller.fetchDebtAgingReport();
      if (!context.mounted) return;
      final brackets = report.brackets
          .where((b) => b.totalOutstanding > Decimal.zero)
          .toList(growable: false);
      if (brackets.isEmpty) {
        SpToast.info(context, 'Hatırlatılacak borçlu daire yok.');
        return;
      }
      await runBatchPaymentReminders(
        context,
        brackets: brackets,
        repository: RepositoryRegistry.paymentsPhase3(),
        onRemindersSent: () => controller.fetchSiteManagerOverview(
          siteId: controller.currentManagedSite?.id,
          period: controller.selectedDuesMonth,
          includeAncillaryData: false,
        ),
      );
    } catch (error) {
      if (context.mounted) {
        SpToast.error(context, AppStrings.userErrorMessage(error));
      }
    }
  }
}
