part of 'fiscal_year_page.dart';

extension _WaitingMonthsClose on _FiscalYearPageState {
  Future<void> _pickDecisionDate() async {
    final now = _siteToday ?? DateTime.now();
    final initial = financeDate(_decisionDateController.text) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(now) ? now : initial,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _decisionDateController.text = financeDateText(picked);
      _decisionError = null;
    });
  }

  Future<void> _closeWaitingMonths(FiscalYearOverview year) async {
    final closedIds = [
      for (final month in year.months)
        if (month.isClosable) month.periodId!,
    ];
    if (closedIds.isEmpty) return;
    final listRepository = widget.periodList ?? RepositoryRegistry.accountant();
    final controller = BillingPeriodCloseController(repository: widget.periods);
    try {
      final periods = await listRepository.periods(null);
      final ordered = [
        for (final id in closedIds)
          ...periods.where((period) => period.id == id),
      ];
      for (final period in ordered) {
        if (!mounted) break;
        final closed = await launchCloseWizard(
          context,
          host: CloseWizardHost(
            loadSummary: listRepository.periodSummary,
            loadPeriods: () => _refreshChecks(year.year),
            loadOverview: () => _refreshChecks(year.year),
          ),
          closeController: controller,
          period: period,
        );
        if (!closed) break;
      }
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Waiting months could not be closed in turn',
        tag: 'YearClose',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        SpToast.error(context, AppStrings.userErrorMessage(error));
      }
    } finally {
      controller.dispose();
    }
    if (mounted) await _load(year.year);
  }

  /// Reads the year checks again without the loading spinner, so balances typed
  /// for other accounts stay on screen.
  Future<void> _refreshChecks(int year) async {
    final generation = _generation;
    try {
      final checks = await _repository.yearCloseChecks(year);
      if (!mounted || generation != _generation) return;
      _refreshState(() => _checks = checks);
    } catch (error) {
      AppLogger.warn(
        'Fiscal year checks could not be read again',
        tag: 'YearClose',
        error: error,
      );
      if (mounted && generation == _generation) await _load(year);
    }
  }

  /// Whether an ended `OPEN` year can be moved to closing from this page.
  bool _canStartOpenYear(FiscalYearOverview year) {
    if (year.state != 'OPEN') return false;
    final end = DateTime.tryParse(year.endDate ?? '');
    if (end == null) return false;
    final today = _siteToday ?? DateTime.now();
    final day = DateTime(today.year, today.month, today.day);
    return end.isBefore(day);
  }

  Future<void> _startYearClose(FiscalYearOverview year) async {
    if (_startingYearClose) return;
    _startingYearClose = true;
    if (mounted) setState(() {});
    try {
      if (year.state == 'OPEN') {
        try {
          await _repository.startFiscalYearClose(year.year);
        } catch (error, stackTrace) {
          AppLogger.warn(
            'Fiscal year close could not be started',
            tag: 'YearClose',
            error: error,
            stackTrace: stackTrace,
          );
          if (!mounted) return;
          SpToast.error(context, AppStrings.userErrorMessage(error));
          return;
        }
        if (!mounted) return;
        await _load(year.year);
        if (!mounted) return;
      }
      await _pushYearCloseWizard(context, year.year, _repository, _periods);
      if (mounted) await _load(year.year);
    } finally {
      _startingYearClose = false;
      if (mounted) setState(() {});
    }
  }
}
