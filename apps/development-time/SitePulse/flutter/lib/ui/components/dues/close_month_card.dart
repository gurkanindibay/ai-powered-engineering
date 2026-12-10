import 'dart:async';

import 'package:flutter/material.dart';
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
  });

  final List<DuesPeriodItem> periods;
  final CloseWizardHost host;
  final PaymentsPhase3Repository? repository;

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

  @override
  void initState() {
    super.initState();
    if (widget.periods.isEmpty) unawaited(widget.host.loadPeriods());
    _reloadIfChanged();
  }

  @override
  void didUpdateWidget(covariant CloseMonthCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reloadIfChanged();
  }

  @override
  void dispose() {
    _closeController.dispose();
    super.dispose();
  }

  DuesPeriodItem? get _oldestOpen {
    for (final period in DuesPeriodLifecycle(widget.periods).chronological) {
      if (period.periodStatus == DuesPeriodStatus.active) return period;
    }
    return null;
  }

  void _reloadIfChanged() {
    final period = _oldestOpen;
    final signature = '${period?.siteId}:${period?.id}';
    if (signature == _loadedSignature) return;
    _loadedSignature = signature;
    unawaited(_load(period));
  }

  Future<void> _load(DuesPeriodItem? period) async {
    final generation = ++_generation;
    final evaluation = period == null
        ? null
        : await _closeController.evaluateClose(period.id);
    if (!mounted || generation != _generation) return;
    setState(() {
      _period = period;
      _evaluation = evaluation;
    });
  }

  Future<void> _open(DuesPeriodItem period) async {
    await launchCloseWizard(
      context,
      host: widget.host,
      closeController: _closeController,
      period: period,
      onBusy: (busy) {
        if (mounted) setState(() => _busy = busy);
      },
    );
    // A cancelled wizard may follow a fix made elsewhere, so check again.
    if (mounted) await _load(_oldestOpen);
  }

  @override
  Widget build(BuildContext context) {
    final period = _period;
    final checks = _evaluation?.checks;
    if (period == null ||
        checks == null ||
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
