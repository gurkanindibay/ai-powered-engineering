part of 'owners_residents_module_page.dart';

/// What the manager can do right after a tenant move-in (#2261 UX7-1, UX7-11).
extension _MoveInResultActions on _OwnersResidentsModulePageState {
  Widget? _moveInResultActions(
    BuildContext ctx,
    HomeOwnerItem ho,
    AdvanceExitSettlementChoice settlementChoice,
  ) {
    if (widget.controller.userSession.role != UserRole.siteManager) return null;
    return widget.controller.userSession.role == UserRole.siteManager
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Site davet bağlantısı kiracıya gönderilebilir. '
                'Kayıt başvurusu yönetici onayı gerektirir.',
              ),
              const SizedBox(height: 8),
              testId(
                'module_invite_tenant_btn',
                OutlinedButton.icon(
                  key: const Key('module_invite_tenant_btn'),
                  onPressed: () => _OccupancyActions(this)._inviteTenant(ctx, ho),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Uygulama daveti oluştur'),
                ),
              ),
              const SizedBox(height: 8),
              if (settlementChoice != AdvanceExitSettlementChoice.keep) ...[
                testId(
                  'module_move_in_pending_refund',
                  OutlinedButton.icon(
                    key: const Key('module_move_in_pending_refund'),
                    onPressed: () => AdvanceExitSettlementQueuePage.open(ctx),
                    icon: const Icon(Icons.assignment_turned_in_outlined),
                    label: const Text('Avans talebini onayla'),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              testId(
                'module_move_in_pending_corrections',
                OutlinedButton.icon(
                  key: const Key('module_move_in_pending_corrections'),
                  onPressed: () => openFinanceHubSection(
                    ctx,
                    section: FinanceSection.corrections,
                  ),
                  icon: const Icon(Icons.build_outlined),
                  label: const Text('Düzeltme taleplerini aç'),
                ),
              ),
            ],
          )
        : null;
  }
}
