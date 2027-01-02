part of 'fiscal_year_page.dart';

Future<SiteModeStatus?> _loadYearCloseMode(
  PaymentsPhase3Repository periods,
  UserRole role,
) async {
  if (role != UserRole.siteManager) return null;
  try {
    return await periods.siteMode();
  } catch (error, stackTrace) {
    AppLogger.warn(
      'Year close authority could not be read',
      tag: 'YearClose',
      error: error,
      stackTrace: stackTrace,
    );
    return null;
  }
}

List<Widget> _yearCloseActions(
  bool isClosing,
  UserRole role,
  SiteModeStatus? mode,
  VoidCallback start,
  VoidCallback retry, {
  int waitingMonths = 0,
  VoidCallback? onCloseWaiting,
  bool starting = false,
}) {
  if (!isClosing) return const [];
  if (role == UserRole.siteManager && mode?.hasAccountant == true) {
    return [
      const SizedBox(height: 24),
      testId(
        'year_close_accountant_note',
        const Text(
          'Yıl sonu kapanışını atanan muhasebeci yapar.',
          key: Key('year_close_accountant_note'),
        ),
      ),
    ];
  }
  if (role == UserRole.siteManager && mode == null) {
    return [
      const SizedBox(height: 24),
      testId(
        'year_close_mode_retry',
        TextButton(
          key: const Key('year_close_mode_retry'),
          onPressed: retry,
          child: const Text('Kapanış yetkisi alınamadı. Tekrar dene'),
        ),
      ),
    ];
  }
  if (role != UserRole.accountant &&
      !(role == UserRole.siteManager && mode?.hasAccountant == false)) {
    return const [];
  }
  return [
    const SizedBox(height: 24),
    Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        testId(
          'year_close_start',
          FilledButton(
            key: const Key('year_close_start'),
            onPressed: starting ? null : start,
            child: const Text('Yıl sonu kapanışını başlat'),
          ),
        ),
        if (waitingMonths > 0 && onCloseWaiting != null)
          testId(
            'year_close_waiting_months',
            OutlinedButton.icon(
              key: const Key('year_close_waiting_months'),
              onPressed: onCloseWaiting,
              icon: const Icon(Icons.playlist_play_outlined),
              label: Text('Bekleyen $waitingMonths ayı sırayla kapat'),
            ),
          ),
      ],
    ),
  ];
}

Future<void> _pushYearCloseWizard(
  BuildContext context,
  int year,
  FiscalYearRepository repository,
  PaymentsPhase3Repository periods,
) async {
  await AppFullscreenPage.push<bool>(
    context: context,
    builder: (_) => YearCloseWizard(
      year: year,
      repository: repository,
      periods: periods,
    ),
  );
}
