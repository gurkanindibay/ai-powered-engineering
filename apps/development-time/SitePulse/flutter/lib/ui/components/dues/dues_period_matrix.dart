import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../testing/test_id.dart';
import '../../dashboard/dashboard_controller.dart';
import '../../design_system/sp_feedback.dart';
import '../../payments/finance_hub_page.dart';
import '../app_fullscreen_page.dart';
import '../sp_dialog_pages.dart';
import 'dues_accrual_dialog.dart';
import 'billing_period_close_controller.dart';

/// Billing periods of the site with their state and open / close actions.
class DuesPeriodMatrix extends StatefulWidget {
  final DashboardController controller;

  /// Opens the receivables view filtered to one period (the "units owing" link).
  final void Function(String periodName)? onOpenCollections;

  /// Source of the pending reopen requests; defaults to the registered one.
  final PaymentsPhase3Repository? repository;

  /// Payment state changes invalidate the live figures even when period
  /// statuses and accrual labels are unchanged.
  final Listenable? collectionUpdates;

  const DuesPeriodMatrix({
    super.key,
    required this.controller,
    this.onOpenCollections,
    this.repository,
    this.collectionUpdates,
  });

  @override
  State<DuesPeriodMatrix> createState() => _DuesPeriodMatrixState();
}

class _DuesPeriodMatrixState extends State<DuesPeriodMatrix> {
  DashboardController get controller => widget.controller;

  /// Set while a close request loads its summary, so a second tap cannot open
  /// the close page twice.
  bool _closeInFlight = false;
  final _closeController = BillingPeriodCloseController();

  /// Live collection figures per period id; a period without an entry shows none.
  Map<String, DuesPeriodCollection> _collections = {};
  String _loadedSignature = '';
  int _collectionRequestGeneration = 0;
  BillingPeriodClosePolicy? _closePolicy;
  bool _savingClosePolicy = false;

  /// Periods that already have a reopen request waiting for a decision.
  Set<String> _pendingReopenPeriodIds = const {};

  @override
  void initState() {
    super.initState();
    controller.addListener(_reloadCollectionsIfPeriodsChanged);
    widget.collectionUpdates?.addListener(_reloadCollectionsAfterPaymentChange);
    _reloadCollectionsIfPeriodsChanged();
    _loadPendingReopenRequests();
    unawaited(_loadClosePolicy());
  }

  @override
  void didUpdateWidget(covariant DuesPeriodMatrix oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_reloadCollectionsIfPeriodsChanged);
      widget.controller.addListener(_reloadCollectionsIfPeriodsChanged);
      _loadedSignature = '';
    }
    if (oldWidget.collectionUpdates != widget.collectionUpdates) {
      oldWidget.collectionUpdates?.removeListener(
        _reloadCollectionsAfterPaymentChange,
      );
      widget.collectionUpdates?.addListener(
        _reloadCollectionsAfterPaymentChange,
      );
      _reloadCollectionsAfterPaymentChange();
    } else if (oldWidget.controller != widget.controller) {
      _reloadCollectionsIfPeriodsChanged();
    }
  }

  Future<void> _loadClosePolicy() async {
    final policy = await _closeController.loadPolicy();
    if (mounted && policy != null) setState(() => _closePolicy = policy);
  }

  Future<void> _saveClosePolicy(BillingPeriodClosePolicy policy) async {
    if (_savingClosePolicy) return;
    setState(() => _savingClosePolicy = true);
    final saved = await _closeController.savePolicy(policy);
    if (!mounted) return;
    setState(() => _savingClosePolicy = false);
    if (saved) {
      setState(() => _closePolicy = _closeController.policy);
      SpToast.success(context, 'Dönem kapatma ayarları kaydedildi.');
    } else {
      SpToast.error(context, 'Dönem kapatma ayarları kaydedilemedi.');
    }
  }

  @override
  void dispose() {
    controller.removeListener(_reloadCollectionsIfPeriodsChanged);
    widget.collectionUpdates?.removeListener(
      _reloadCollectionsAfterPaymentChange,
    );
    _closeController.dispose();
    super.dispose();
  }

  void _reloadCollectionsIfPeriodsChanged() {
    final signature = _periodsSignature();
    if (signature == _loadedSignature) return;
    _loadedSignature = signature;
    _reloadCollections(signature);
  }

  String _periodsSignature() => controller.duesPeriods
      .map((p) => '${p.id}:${p.periodStatus.name}:${p.accrualProgressLabel}')
      .join('|');

  void _reloadCollectionsAfterPaymentChange() {
    final signature = _periodsSignature();
    _loadedSignature = signature;
    _reloadCollections(signature);
  }

  void _reloadCollections(String signature) {
    final generation = ++_collectionRequestGeneration;
    unawaited(_loadCollections(signature, generation));
  }

  Future<void> _loadCollections(String signature, int generation) async {
    final periods = List<DuesPeriodItem>.of(controller.duesPeriods);
    final figures = await Future.wait(
      periods.map((period) => controller.fetchDuesPeriodCollection(period.id)),
    );
    final loaded = <String, DuesPeriodCollection>{};
    for (var index = 0; index < periods.length; index++) {
      final collection = figures[index];
      if (collection != null) loaded[periods[index].id] = collection;
    }
    if (!mounted ||
        signature != _loadedSignature ||
        generation != _collectionRequestGeneration) {
      return;
    }
    setState(() => _collections = loaded);
  }

  Future<void> _loadPendingReopenRequests() async {
    try {
      final repository =
          widget.repository ?? RepositoryRegistry.paymentsPhase3();
      final pending = await repository.periodReopenRequests(status: 'PENDING');
      if (!mounted) return;
      setState(() {
        _pendingReopenPeriodIds = {for (final r in pending) r.periodId};
      });
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Pending reopen requests could not be loaded',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    String stateLabel(DuesPeriodStatus status) => switch (status) {
      DuesPeriodStatus.draft => 'TASLAK',
      DuesPeriodStatus.active => 'AÇIK',
      DuesPeriodStatus.closed => 'KAPALI',
    };

    SpTone stateTone(DuesPeriodStatus status) => switch (status) {
      DuesPeriodStatus.draft => SpTone.warning,
      DuesPeriodStatus.active => SpTone.success,
      DuesPeriodStatus.closed => SpTone.neutral,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Aidat dönemi durumları',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (_closePolicy case final policy?) ...[
              testId(
                'billing_period_auto_close_toggle',
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Dönemi otomatik kapat'),
                  subtitle: Text(
                    'Ayın ${policy.autoCloseDay}. gününde, önceki ay kapanır. Varsayılan kapalıdır.',
                  ),
                  value: policy.autoCloseEnabled,
                  onChanged: _savingClosePolicy
                      ? null
                      : (value) => _saveClosePolicy(
                          (_closePolicy ?? policy).copyWith(
                            autoCloseEnabled: value,
                          ),
                        ),
                ),
              ),
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  testId(
                    'billing_period_auto_close_day',
                    TextButton(
                      onPressed: _savingClosePolicy
                          ? null
                          : () async {
                              final day = await showSpSelection<int>(
                                context: context,
                                title: 'Otomatik kapatma günü',
                                options: List.generate(
                                  25,
                                  (index) => index + 4,
                                ),
                                labelOf: (value) => 'Ayın $value. günü',
                                selected: policy.autoCloseDay,
                                idOf: (value) => 'auto_close_day_$value',
                              );
                              if (day != null) {
                                await _saveClosePolicy(
                                  (_closePolicy ?? policy).copyWith(
                                    autoCloseDay: day,
                                  ),
                                );
                              }
                            },
                      child: Text('Kapatma günü: ${policy.autoCloseDay}'),
                    ),
                  ),
                  testId(
                    'billing_period_max_open',
                    TextButton(
                      onPressed: _savingClosePolicy
                          ? null
                          : () async {
                              final count = await showSpSelection<int>(
                                context: context,
                                title: 'En fazla açık dönem',
                                options: List.generate(
                                  12,
                                  (index) => index + 1,
                                ),
                                labelOf: (value) => '$value dönem',
                                selected: policy.maxOpenPeriods,
                                idOf: (value) => 'max_open_periods_$value',
                              );
                              if (count != null) {
                                await _saveClosePolicy(
                                  (_closePolicy ?? policy).copyWith(
                                    maxOpenPeriods: count,
                                  ),
                                );
                              }
                            },
                      child: Text(
                        'Açık dönem sınırı: ${policy.maxOpenPeriods}',
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            _buildCollectionTable(context),
            const SizedBox(height: AppSpacing.sm),
            ...controller.duesPeriods.map(
              (period) => Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(period.periodName),
                              const SizedBox(height: 2),
                              Text(
                                period.accrualProgressLabel,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        testId(
                          'period_status_${period.id}',
                          SpStatusBadge(
                            label: stateLabel(period.periodStatus),
                            tone: stateTone(period.periodStatus),
                          ),
                        ),
                        if (_pendingReopenPeriodIds.contains(period.id)) ...[
                          const SizedBox(width: AppSpacing.xs),
                          testId(
                            'period_reopen_pending_${period.id}',
                            SpStatusBadge(
                              key: Key('period_reopen_pending_${period.id}'),
                              label: 'AÇMA BEKLİYOR',
                              tone: SpTone.warning,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      alignment: WrapAlignment.start,
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        if (period.periodStatus != DuesPeriodStatus.closed &&
                            period.isFullyAccrued)
                          testId(
                            'period_action_accrue_${period.id}',
                            SpStatusBadge(
                              key: Key('period_action_accrue_${period.id}'),
                              label: period.accrualActionLabel,
                              tone: SpTone.success,
                            ),
                            label: period.accrualActionLabel,
                          )
                        else
                          _buildPeriodActionButton(
                            id: 'period_action_accrue_${period.id}',
                            label: period.accrualActionLabel,
                            enabled: period.canAccrue,
                            onPressed: () {
                              controller.setSelectedDuesMonth(
                                period.periodName,
                              );
                              showAccrueDuesDialog(context, controller);
                            },
                          ),
                        _buildPeriodActionButton(
                          id: 'period_action_close_${period.id}',
                          label: 'Dönemi kapat',
                          enabled:
                              period.periodStatus == DuesPeriodStatus.active &&
                              !_closeInFlight,
                          onPressed: () => _closeBillingPeriod(context, period),
                        ),
                        if (period.periodStatus == DuesPeriodStatus.active &&
                            controller.duesPeriods.any(
                              (candidate) =>
                                  candidate.id != period.id &&
                                  candidate.periodStatus ==
                                      DuesPeriodStatus.active,
                            ))
                          _buildPeriodActionButton(
                            id: 'period_action_close_through_${period.id}',
                            label: 'Kapat: bu ay ve öncesi',
                            enabled: !_closeInFlight,
                            onPressed: () =>
                                _closeBillingPeriodsThrough(context, period),
                          ),
                        _buildPeriodActionButton(
                          id: 'period_action_reopen_${period.id}',
                          label: 'Yeniden açma iste',
                          enabled:
                              period.periodStatus == DuesPeriodStatus.closed &&
                              !_pendingReopenPeriodIds.contains(period.id),
                          onPressed: () =>
                              _requestBillingPeriodReopen(context, period),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One row per period: the immutable close figures next to the live
  /// post-close collection figures.
  Widget _buildCollectionTable(BuildContext context) {
    const labels = [
      'Dönem',
      'Tahakkuk',
      'Kapanışa kadar',
      'Kapanıştan sonra',
      'Düzeltme',
      'Bugün açık',
      '% tahsil',
      'Borçlu daire',
    ];
    Widget cell(Widget child) =>
        Padding(padding: const EdgeInsets.all(AppSpacing.xs), child: child);
    TableRow row(DuesPeriodItem period) {
      final figures = _collections[period.id];
      Widget money(String key, Decimal? value) => cell(
        testId(
          'period_${key}_${period.id}',
          Text(value == null ? '—' : formatTry(value)),
        ),
      );
      Widget collectedAfterClose() => cell(
        testId(
          'period_collected_after_close_${period.id}',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                figures == null ? '—' : formatTry(figures.collectedAfterClose),
              ),
              if (figures != null)
                Text(
                  'Gecikme bedeli: ${formatTry(figures.lateFeesAfterClose)}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
            ],
          ),
        ),
      );
      return TableRow(
        children: [
          cell(Text(period.periodName)),
          money('accrued', figures?.accrued),
          money('collected_by_close', figures?.collectedByClose),
          collectedAfterClose(),
          money('corrections_after_close', figures?.correctionsAfterClose),
          money('open_today', figures?.currentOutstanding),
          cell(
            testId(
              'period_collected_percent_${period.id}',
              Text(
                figures == null
                    ? '—'
                    : '%${figures.collectedPercent.toStringAsFixed(1)}',
              ),
            ),
          ),
          figures == null
              ? cell(const Text('—'))
              : testId(
                  'period_units_owing_${period.id}',
                  TextButton(
                    key: Key('period_units_owing_${period.id}'),
                    onPressed: widget.onOpenCollections == null
                        ? null
                        : () => widget.onOpenCollections!(period.periodName),
                    child: Text('${figures.unitsOwing}'),
                  ),
                ),
        ],
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            children: [
              for (final label in labels)
                cell(
                  Text(label, style: Theme.of(context).textTheme.labelLarge),
                ),
            ],
          ),
          for (final period in controller.duesPeriods) row(period),
        ],
      ),
    );
  }

  Widget _buildPeriodActionButton({
    required String id,
    required String label,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    return testId(
      id,
      OutlinedButton(
        key: Key(id),
        onPressed: enabled ? onPressed : null,
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        ),
        child: Text(label, maxLines: 1, softWrap: false),
      ),
      label: label,
      enabled: enabled,
      button: true,
      onTap: enabled ? onPressed : null,
    );
  }

  Future<void> _closeBillingPeriod(
    BuildContext context,
    DuesPeriodItem period,
  ) async {
    setState(() => _closeInFlight = true);
    final DuesPeriodSummary? summary;
    try {
      summary = await controller.fetchDuesPeriodSummary(period.id);
    } finally {
      if (mounted) setState(() => _closeInFlight = false);
    }
    if (!context.mounted) return;
    final confirmed = await showSpPage<bool>(
      context: context,
      builder: (_) => _ClosePeriodPage(period: period, summary: summary),
    );
    if (confirmed != true || !context.mounted) return;
    final succeeded = await controller.closeDuesPeriod(period.id);
    if (!context.mounted) return;
    if (succeeded) {
      SpToast.success(context, '${period.periodName} dönemi kapatıldı.');
    } else {
      SpToast.error(
        context,
        'Aidat dönemi kapatılamadı. Lütfen yeniden deneyin.',
      );
    }
  }

  Future<void> _closeBillingPeriodsThrough(
    BuildContext context,
    DuesPeriodItem period,
  ) async {
    final confirmed = await showSpPage<bool>(
      context: context,
      builder: (_) => SpAlertPage(
        title: const Text('Dönemleri sırayla kapat'),
        content: Text(
          '${period.periodName} ve daha önceki açık dönemler kronolojik sırayla kapatılıp raporları sabitlenecek. Devam edilsin mi?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          testId(
            'period_close_through_confirm_${period.id}',
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Dönemleri kapat'),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    setState(() => _closeInFlight = true);
    final succeeded = await _closeController.closeThrough(period.id);
    if (succeeded) {
      await controller.fetchDuesPeriods();
      await controller.fetchSiteManagerOverview();
    }
    if (mounted) setState(() => _closeInFlight = false);
    if (!context.mounted) return;
    if (succeeded) {
      SpToast.success(
        context,
        '${period.periodName} ve önceki açık dönemler kapatıldı.',
      );
    } else {
      SpToast.error(context, 'Dönemler kapatılamadı. Lütfen yeniden deneyin.');
    }
  }

  /// Opens the finance desk on the requests section, where a pending
  /// reopen request is approved or rejected.
  Future<void> _openReopenRequests(BuildContext context) async {
    await AppFullscreenPage.push<Object?>(
      context: context,
      builder: (_) => FinanceHubPage(
        siteName: widget.controller.currentManagedSite?.name ?? '',
        initialSection: FinanceSection.requests,
      ),
    );
    if (mounted) await _loadPendingReopenRequests();
  }

  Future<void> _requestBillingPeriodReopen(
    BuildContext context,
    DuesPeriodItem period,
  ) async {
    final reason = await showSpPage<String>(
      context: context,
      builder: (_) => _ReopenReasonPage(periodId: period.id),
    );
    if (reason == null || !context.mounted) return;
    final succeeded = await controller.requestDuesPeriodReopen(
      period.id,
      reason,
    );
    if (!context.mounted) return;
    if (succeeded) {
      await _loadPendingReopenRequests();
      if (!context.mounted) return;
      SpToast.show(
        context,
        'Yeniden açma isteği Finans Masası > Talepler bölümüne eklendi.',
        ToastKind.success,
        action: SnackBarAction(
          label: 'Talepleri aç',
          onPressed: () => _openReopenRequests(context),
        ),
      );
    } else {
      SpToast.error(
        context,
        'Yeniden açma isteği gönderilemedi. Lütfen yeniden deneyin.',
      );
    }
  }
}

/// Close confirmation that shows what closing does and does not do: the live
/// period figures, plus the notice that unpaid dues carry forward.
class _ClosePeriodPage extends StatelessWidget {
  const _ClosePeriodPage({required this.period, required this.summary});

  final DuesPeriodItem period;
  final DuesPeriodSummary? summary;

  @override
  Widget build(BuildContext context) {
    final figures = summary;
    return SpAlertPage(
      title: const Text('Aidat dönemini kapat'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${period.periodName} dönemi kapatılsın mı?'),
          const SizedBox(height: AppSpacing.sm),
          if (figures != null)
            testId(
              'period_close_summary_${period.id}',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Tahakkuk: ${formatTry(figures.accrued)}'),
                  Text('Tahsil edilen: ${formatTry(figures.collected)}'),
                  Text('Kalan borç: ${formatTry(figures.outstanding)}'),
                  Text('Borcu olan daire sayısı: ${figures.unitsOwing}'),
                ],
              ),
            )
          else
            const Text('Dönem özeti şu an yüklenemedi.'),
          const SizedBox(height: AppSpacing.sm),
          testId(
            'period_close_notice_${period.id}',
            const Text(
              'Ödenmemiş aidatlar sonraki döneme devredilir. Geç ödemeler '
              'kabul edilir ve açık ayda kaydedilir. Kapanış yalnızca bu '
              'dönemin raporunu sabitler.',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Vazgeç'),
        ),
        testId(
          'period_close_confirm_${period.id}',
          ElevatedButton(
            key: Key('period_close_confirm_${period.id}'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Dönemi kapat'),
          ),
        ),
      ],
    );
  }
}

/// Owns the reason controller for the lifetime of the page route, so it is
/// disposed only after the exit transition finished. Disposing it from the
/// caller right after `pop` leaves the still-mounted `TextFormField` listening
/// to a disposed controller (`_dependents.isEmpty` assertion).
class _ReopenReasonPage extends StatefulWidget {
  const _ReopenReasonPage({required this.periodId});

  final String periodId;

  @override
  State<_ReopenReasonPage> createState() => _ReopenReasonPageState();
}

class _ReopenReasonPageState extends State<_ReopenReasonPage> {
  final _reasonController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SpAlertPage(
      title: const Text('Dönemi yeniden açma isteği'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            testId(
              'period_reopen_hint_${widget.periodId}',
              Text(
                key: Key('period_reopen_hint_${widget.periodId}'),
                'Geç ödemeler ve düzeltmeler için dönemi yeniden açmanız '
                'gerekmez; bunlar açık ayda kaydedilir. Yeniden açma yalnızca '
                'kapanmış dönemin kendisini değiştirmek içindir.',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            testId(
              'period_reopen_reason_${widget.periodId}',
              TextFormField(
                textInputAction: TextInputAction.newline,
                key: Key('period_reopen_reason_${widget.periodId}'),
                controller: _reasonController,
                autofocus: true,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'İstek nedeni',
                  border: OutlineInputBorder(),
                ),
                validator: (value) =>
                    value == null || value.trim().runes.length < 5
                    ? 'Lütfen en az 5 karakterlik bir neden yazın.'
                    : null,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
        testId(
          'period_reopen_submit_${widget.periodId}',
          ElevatedButton(
            onPressed: () {
              if (_formKey.currentState!.validate()) {
                Navigator.of(context).pop(_reasonController.text.trim());
              }
            },
            child: const Text('İstek gönder'),
          ),
        ),
      ],
    );
  }
}
