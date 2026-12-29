import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';

import '../../../l10n/app_strings.dart';
import '../tr_formats.dart';
import '../../../testing/test_id.dart';

/// Billing period card shown under the dues month selector.
///
/// The top half follows the selected month (status, accrual progress,
/// figures and the next step); the bottom half always summarises every
/// period (a tappable month timeline, status counts and totals).
class DuesPeriodOverview extends StatefulWidget {
  const DuesPeriodOverview({
    super.key,
    required this.periods,
    required this.selectedMonth,
    required this.loadCollection,
    required this.onSelectMonth,
    required this.onManage,
    this.collectionUpdates,
  });

  final List<DuesPeriodItem> periods;

  /// The month chosen in the selector; matched against period names.
  final String selectedMonth;

  /// Live collection figures of one period, or null when unavailable.
  final Future<DuesPeriodCollection?> Function(String periodId) loadCollection;

  /// Selects a month from the timeline.
  final ValueChanged<String> onSelectMonth;

  /// Opens the full period management page.
  final VoidCallback onManage;

  /// Payment changes that invalidate the figures.
  final Listenable? collectionUpdates;

  @override
  State<DuesPeriodOverview> createState() => _DuesPeriodOverviewState();
}

class _DuesPeriodOverviewState extends State<DuesPeriodOverview> {
  Map<String, DuesPeriodCollection> _collections = {};
  String _loadedSignature = '';
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    widget.collectionUpdates?.addListener(_reload);
    _reloadIfChanged();
  }

  @override
  void didUpdateWidget(covariant DuesPeriodOverview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collectionUpdates != widget.collectionUpdates) {
      oldWidget.collectionUpdates?.removeListener(_reload);
      widget.collectionUpdates?.addListener(_reload);
    }
    _reloadIfChanged();
  }

  @override
  void dispose() {
    widget.collectionUpdates?.removeListener(_reload);
    super.dispose();
  }

  String get _signature => widget.periods
      .map((p) => '${p.id}:${p.status}:${p.accruedUnitsCount}')
      .join('|');

  void _reloadIfChanged() {
    if (_signature != _loadedSignature) _reload();
  }

  void _reload() {
    _loadedSignature = _signature;
    final generation = ++_generation;
    final periods = List.of(widget.periods);
    unawaited(() async {
      final figures = await Future.wait(
        periods.map((p) => widget.loadCollection(p.id)),
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _collections = {
          for (var i = 0; i < periods.length; i++)
            if (figures[i] case final figure?) periods[i].id: figure,
        };
      });
    }());
  }

  static String _chipLabel(DuesPeriodItem period) {
    final state = DuesPeriodLifecycle.stateLabel(period.periodStatus);
    return state == null ? period.periodName : '${period.periodName} $state';
  }

  static SpTone _statusTone(DuesPeriodStatus status) => switch (status) {
    DuesPeriodStatus.draft => SpTone.warning,
    DuesPeriodStatus.active => SpTone.success,
    DuesPeriodStatus.closed => SpTone.neutral,
    DuesPeriodStatus.reopened => SpTone.warning,
    DuesPeriodStatus.locked => SpTone.neutral,
    DuesPeriodStatus.unknown => SpTone.danger,
  };

  static Color _statusColor(BuildContext context, DuesPeriodStatus status) =>
      switch (status) {
        DuesPeriodStatus.draft => AppColors.accentOrange,
        DuesPeriodStatus.active => AppColors.accentGreen,
        DuesPeriodStatus.closed => Theme.of(context).colorScheme.outline,
        DuesPeriodStatus.reopened => AppColors.accentOrange,
        DuesPeriodStatus.locked => Theme.of(context).colorScheme.outline,
        DuesPeriodStatus.unknown => Theme.of(context).colorScheme.error,
      };

  @override
  Widget build(BuildContext context) {
    final lifecycle = DuesPeriodLifecycle(widget.periods);
    DuesPeriodItem? selected;
    for (final period in widget.periods) {
      if (period.periodName == widget.selectedMonth) selected = period;
    }
    return testId(
      'period_overview',
      Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSelected(context, lifecycle, selected),
              const Divider(height: AppSpacing.lg),
              _buildAllPeriods(context, lifecycle, selected),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSelected(
    BuildContext context,
    DuesPeriodLifecycle lifecycle,
    DuesPeriodItem? period,
  ) {
    final textTheme = Theme.of(context).textTheme;
    if (period == null) {
      return Text(
        widget.selectedMonth.isEmpty
            ? 'Bir ay seçin.'
            : '${widget.selectedMonth} için aidat dönemi yok.',
        style: textTheme.bodySmall,
      );
    }
    final figures = _collections[period.id];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${period.periodName} dönemi',
                style: textTheme.titleSmall,
              ),
            ),
            if (DuesPeriodLifecycle.stateLabel(period.periodStatus)
                case final state?)
              testId(
                'selected_period_status',
                SpStatusBadge(
                  key: const Key('selected_period_status'),
                  label: state,
                  tone: _statusTone(period.periodStatus),
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(period.accrualProgressLabel, style: textTheme.bodySmall),
        const SizedBox(height: AppSpacing.xs),
        testId(
          'selected_period_guidance',
          Text(
            lifecycle.guidance(period),
            style: textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (figures != null) ...[
          const SizedBox(height: AppSpacing.sm),
          if ((figures.accruedLateFees ?? Decimal.zero) > Decimal.zero)
            testId(
              'selected_period_accrual_breakdown',
              Text(
                'Ana tahakkuk ${formatTry(figures.accrued - figures.accruedLateFees!)} + '
                '${formatTry(figures.accruedLateFees!)} gecikme = ${formatTry(figures.accrued)}',
                style: textTheme.bodySmall,
              ),
            ),
          testId(
            'selected_period_figures',
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                _figure(
                  context,
                  'Tahakkuk (kayıtlı zam dahil)',
                  formatTry(figures.accrued),
                ),
                _figure(
                  context,
                  'Tahsil edilen (kayıtlı zam dahil)',
                  formatTry(
                    figures.collectedByClose + figures.collectedAfterClose,
                  ),
                ),
                // A closed month's frozen figure is told apart from the live one.
                if (period.periodStatus.hasCloseHistory) ...[
                  _figure(
                    context,
                    'Bunun kapanışa kadarı (sabit)',
                    formatTry(figures.collectedByClose),
                  ),
                  _figure(
                    context,
                    'Bunun kapanıştan sonrası (güncel)',
                    formatTry(figures.collectedAfterClose),
                  ),
                ],
                _figure(
                  context,
                  'Bugün açık (kayıtlı zam dahil)',
                  formatTry(figures.currentOutstanding),
                ),
                _figure(
                  context,
                  AppStrings.periodCollectedRate,
                  trRate(figures.collectedPercent),
                ),
                _figure(context, 'Borçlu daire', '${figures.unitsOwing}'),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAllPeriods(
    BuildContext context,
    DuesPeriodLifecycle lifecycle,
    DuesPeriodItem? selected,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final periods = lifecycle.chronological;
    int count(DuesPeriodStatus status) =>
        periods.where((p) => p.periodStatus == status).length;
    final open = count(DuesPeriodStatus.active);
    final closed = count(DuesPeriodStatus.closed);
    final reopened = count(DuesPeriodStatus.reopened);
    final locked = count(DuesPeriodStatus.locked);
    final draft = count(DuesPeriodStatus.draft);
    final unknown = count(DuesPeriodStatus.unknown);
    final openTotal = open + reopened;
    final figures = _collections.values;
    final outstanding = figures.fold(
      Decimal.zero,
      (sum, f) => sum + f.currentOutstanding,
    );
    final accrued = figures.fold(Decimal.zero, (sum, f) => sum + f.accrued);
    final collected = figures.fold(
      Decimal.zero,
      (sum, f) => sum + f.collectedByClose + f.collectedAfterClose,
    );
    final percent = accrued > Decimal.zero
        ? (collected * Decimal.fromInt(100) / accrued).toDecimal(
            // Truncating here would disagree with the server's rounding.
            scaleOnInfinitePrecision: 4,
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Tüm dönemler', style: textTheme.titleSmall)),
            testId(
              'btn_open_period_management',
              OutlinedButton.icon(
                key: const Key('btn_open_period_management'),
                onPressed: widget.onManage,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, kMinTouchTarget),
                ),
                icon: const Icon(Icons.event_note_outlined, size: 16),
                label: const Text('Dönemleri yönet'),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final period in periods)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: _monthChip(context, period, period == selected),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            testId(
              'period_summary_open',
              SpStatusBadge(
                key: const Key('period_summary_open'),
                label: '$open açık',
                tone: openTotal > 1 ? SpTone.warning : SpTone.success,
              ),
            ),
            SpStatusBadge(label: '$closed kapalı', tone: SpTone.neutral),
            if (reopened > 0)
              SpStatusBadge(
                label: '$reopened düzeltiliyor',
                tone: SpTone.warning,
              ),
            if (locked > 0)
              SpStatusBadge(label: '$locked kilitli', tone: SpTone.neutral),
            if (draft > 0)
              SpStatusBadge(label: '$draft taslak', tone: SpTone.warning),
            if (unknown > 0)
              SpStatusBadge(label: '$unknown bilinmiyor', tone: SpTone.danger),
          ],
        ),
        if (openTotal > 1) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            '$openTotal dönem açık. Eski ayları kapatarak raporlarını sabitleyin.',
            style: textTheme.bodySmall,
          ),
        ],
        if (figures.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Devir (açılış) borcu ve bir döneme bağlı olmayan borçlar bu '
            'tutarlara girmez.',
            style: textTheme.bodySmall,
          ),
          testId(
            'all_periods_figures',
            Wrap(
              key: const Key('all_periods_figures'),
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                _figure(
                  context,
                  'Aidat dönemlerinde bugün açık (kayıtlı zam dahil)',
                  formatTry(outstanding),
                ),
                _figure(
                  context,
                  'Toplam tahakkuk (kayıtlı zam dahil)',
                  formatTry(accrued),
                ),
                if (percent != null)
                  _figure(
                    context,
                    AppStrings.allPeriodsCollectedRate,
                    trRate(percent),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _monthChip(
    BuildContext context,
    DuesPeriodItem period,
    bool isSelected,
  ) {
    final color = _statusColor(context, period.periodStatus);
    return testId(
      'period_chip_${period.id}',
      ChoiceChip(
        key: Key('period_chip_${period.id}'),
        selected: isSelected,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        avatar: Icon(Icons.circle, size: 10, color: color),
        label: Text(period.periodName),
        tooltip: _chipLabel(period),
        onSelected: (_) => widget.onSelectMonth(period.periodName),
      ),
      label: _chipLabel(period),
      button: true,
      onTap: () => widget.onSelectMonth(period.periodName),
    );
  }

  Widget _figure(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 110),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: theme.textTheme.labelSmall),
          Text(value, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}
