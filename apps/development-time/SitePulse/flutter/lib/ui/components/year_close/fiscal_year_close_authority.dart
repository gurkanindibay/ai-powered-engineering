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
) {
  if (!isClosing) return const [];
  if (role == UserRole.siteManager && mode?.hasAccountant == true) {
    return const [Text('Yıl sonu kapanışını atanan muhasebeci yapar.')];
  }
  if (role != UserRole.accountant &&
      !(role == UserRole.siteManager && mode?.hasAccountant == false)) {
    return const [];
  }
  return [
    const SizedBox(height: 24),
    testId(
      'year_close_start',
      FilledButton(
        key: const Key('year_close_start'),
        onPressed: start,
        child: const Text('Yıl sonu kapanışını başlat'),
      ),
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
