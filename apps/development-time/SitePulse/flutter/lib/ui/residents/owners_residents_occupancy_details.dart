part of 'owners_residents_module_page.dart';

/// Occupancy history and banking details for a unit.
extension _OccupancyDetails on _OwnersResidentsModulePageState {
  void _openUnitHistory(HomeOwnerItem ho) {
    final historyFuture = widget.controller.fetchOccupancyHistory(ho.unitId);

    AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => FutureBuilder<List<OccupancyHistoryItem>>(
        future: historyFuture,
        builder: (context, snapshot) {
          final historyList = snapshot.data ?? [];
          final isLoading = snapshot.connectionState == ConnectionState.waiting;

          return AppFullscreenPage(
            title: 'Daire Sakin & İkamet Tarihçesi',
            subtitle: '${blockLabel(ho.block)} Daire ${ho.unitNo}',
            bottomBar: AppFullscreenPage.buildBottomBar(
              context: ctx,
              children: [
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(AppStrings.close),
                ),
              ],
            ),
            child: isLoading
                ? const SpSkeletonList()
                : (historyList.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(32),
                            child: Text(
                              'Bu daire için kayıtlı geçmiş ikamet bulunmuyor.',
                            ),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: historyList.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 24),
                          itemBuilder: (c, idx) {
                            final item = historyList[idx];
                            final lines = [
                              '${item.role.toUpperCase() == 'TENANT' ? 'Kiracı' : 'Kat Maliki'} • Giriş: ${item.startDate}'
                                  '${item.endDate != null ? ' • Çıkış: ${item.endDate}' : ' • Devam Ediyor'}',
                              if (item.exitBalance > Decimal.zero)
                                'Kapanış Bakiyesi: ${formatTry(item.exitBalance)} Borç',
                              if (item.notes != null && item.notes!.isNotEmpty)
                                'Not: ${item.notes}',
                            ];
                            return testId(
                              'history_item_${item.id}',
                              ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: item.isActive
                                      ? AppColors.accentGreen.withValues(
                                          alpha: 0.15,
                                        )
                                      : AppColors.border(context),
                                  child: Icon(
                                    item.isActive
                                        ? Icons.person
                                        : Icons.person_outline,
                                    color: item.isActive
                                        ? AppColors.accentGreen
                                        : AppColors.textSecondary(context),
                                  ),
                                ),
                                title: Text(
                                  item.personName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(lines.join('\n')),
                                isThreeLine: lines.length > 1,
                              ),
                            );
                          },
                        )),
          );
        },
      ),
    );
  }

  void _openIbanDetails(HomeOwnerItem ho) {
    AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => AppFullscreenPage(
        title: 'Sanal IBAN & Banka Eşleşme',
        subtitle: '${blockLabel(ho.block)} Daire ${ho.unitNo}',
        bottomBar: AppFullscreenPage.buildBottomBar(
          context: ctx,
          children: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text(AppStrings.close),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface(ctx),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.accentCyan.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Daireye Özel Tahsisli Sanal IBAN',
                    style: TextStyle(
                      color: AppColors.primaryText(context),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SpIbanCopyRow(
                    iban: widget.controller.activeUnit.virtualIban ?? '',
                    compact: true,
                    copyButtonId: 'btn_unit_iban_copy',
                  ),
                  if ((widget.controller.activeUnit.virtualIban ?? '')
                      .trim()
                      .isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Bu IBAN numarasına gönderilen tüm FAST/Havale ödemeleri %100 doğrulukla doğrudan bu dairenin aidat borcuna mahsup edilir.',
                      style: TextStyle(
                        color: AppColors.textSecondary(ctx),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
