import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../testing/test_id.dart';
import 'billing_period_close_controller.dart';
import 'dues_close_wizard.dart';

/// Dashboard entry to the month close wizard (FB-2). It offers the oldest open
/// month once the server says that month has ended (C1), and is absent
/// otherwise.
class CloseMonthCard extends StatefulWidget {
  const CloseMonthCard({
    super.key,
    required this.periods,
    required this.host,
    this.repository,
    this.viewerIsAccountant = false,
  });

  final List<DuesPeriodItem> periods;
  final CloseWizardHost host;
  final PaymentsPhase3Repository? repository;

  /// CL-3: the assigned accountant closes; the manager is told so instead.
  final bool viewerIsAccountant;

  @override
  State<CloseMonthCard> createState() => _CloseMonthCardState();
}

class _CloseMonthCardState extends State<CloseMonthCard> {
  late final BillingPeriodCloseController _closeController =
      BillingPeriodCloseController(repository: widget.repository);
  DuesPeriodItem? _period;
  CloseEvaluation? _evaluation;
  String? _loadedSignature;
  int _generation = 0;
  bool _busy = false;
  bool _evaluationFailed = false;
  SiteModeStatus? _mode;

  @override
  void initState() {
    super.initState();
    if (widget.periods.isEmpty) unawaited(widget.host.loadPeriods());
    BillingPeriodCloseController.siteModeRevision.addListener(_reload);
    _reloadIfChanged();
  }

  void _reload() => unawaited(_load(_oldestOpen));

  @override
  void didUpdateWidget(covariant CloseMonthCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reloadIfChanged();
  }

  @override
  void dispose() {
    BillingPeriodCloseController.siteModeRevision.removeListener(_reload);
    _closeController.dispose();
    super.dispose();
  }

  DuesPeriodItem? get _oldestOpen {
    for (final period in DuesPeriodLifecycle(widget.periods).chronological) {
      // A reopened month is awaiting its close again (#1758).
      if (period.periodStatus == DuesPeriodStatus.active ||
          period.periodStatus == DuesPeriodStatus.reopened) {
        return period;
      }
    }
    return null;
  }

  bool _closedByOther(DuesPeriodItem period) =>
      period.accountantCloses && !widget.viewerIsAccountant;

  void _reloadIfChanged() {
    final period = _oldestOpen;
    final signature =
        '${period?.siteId}:${period?.id}:${period?.accountantCloses}';
    if (signature == _loadedSignature) return;
    _loadedSignature = signature;
    unawaited(_load(period));
  }

  Future<void> _load(DuesPeriodItem? period) async {
    final generation = ++_generation;
    final needsCard = period != null && !_closedByOther(period);
    final mode = period == null ? null : await _closeController.loadSiteMode();
    // FB-1: a simple-mode site waiting for its automatic close has no task.
    final evaluation = needsCard && (mode?.periodTaskDue ?? true)
        ? await _closeController.evaluateClose(period.id)
        : null;
    if (!mounted || generation != _generation) return;
    final failed =
        needsCard && (mode?.periodTaskDue ?? true) && evaluation == null;
    if (failed) {
      AppLogger.warn(
        'Close evaluation failed for period ${period.id}',
        tag: 'DuesPeriods',
      );
    }
    setState(() {
      _mode = mode;
      _period = period;
      _evaluation = evaluation;
      _evaluationFailed = failed;
    });
  }

  Future<void> _open(DuesPeriodItem period) async {
    final closed = await launchCloseWizard(
      context,
      host: widget.host,
      closeController: _closeController,
      period: period,
      onBusy: (busy) {
        if (mounted) setState(() => _busy = busy);
      },
    );
    // Skip re-evaluating the stale period when close succeeded; didUpdateWidget
    // reloads once the parent updates widget.periods.
    if (mounted && !closed) await _load(_oldestOpen);
  }

  @override
  Widget build(BuildContext context) {
    final period = _period;
    if (period == null || !(_mode?.periodTaskDue ?? true)) {
      return const SizedBox.shrink();
    }
    if (_closedByOther(period)) {
      // CL-3: the rule stays visible; the manager has nothing to press.
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: testId(
              'cockpit_close_month_accountant',
              Text(
                '${period.periodName} · Dönemi atanmış muhasebeci kapatır.',
                key: const Key('cockpit_close_month_accountant'),
              ),
            ),
          ),
        ),
      );
    }
    if (_evaluationFailed) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                Text('${period.periodName} · Kontroller yüklenemedi.'),
                testId(
                  'cockpit_close_month_retry',
                  TextButton(
                    key: const Key('cockpit_close_month_retry'),
                    onPressed: _busy ? null : () => _load(period),
                    child: const Text('Tekrar dene'),
                  ),
                  label: 'Tekrar dene',
                  button: true,
                  enabled: !_busy,
                  onTap: _busy ? null : () => _load(period),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final checks = _evaluation?.checks;
    if (checks == null ||
        checks.any((check) => check.checkId == 'C1' && check.isBlocked)) {
      return const SizedBox.shrink();
    }
    final blocked = checks.where((check) => check.isBlocked).length;
    final title = blocked == 0
        ? '${period.periodName} ayı kapatılabilir.'
        : '${period.periodName} ayı için $blocked kontrol kapanışı engelliyor.';
    final action = blocked == 0 ? 'Ayı kapat' : 'Kontrolleri gör';
    final onPressed = _busy ? null : () => _open(period);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              testId('cockpit_close_month_status', Text(title), label: title),
              testId(
                'cockpit_close_month',
                FilledButton(
                  key: const Key('cockpit_close_month'),
                  onPressed: onPressed,
                  child: Text(action),
                ),
                label: action,
                button: true,
                enabled: onPressed != null,
                onTap: onPressed,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
