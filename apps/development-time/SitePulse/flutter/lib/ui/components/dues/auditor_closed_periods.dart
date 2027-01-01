import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_skeleton.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tonal_button.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../../design_system/sp_feedback.dart';
import '../../navigation/sub_view.dart';
import '../app_fullscreen_page.dart';
import 'auditor_finding_page.dart';
import 'billing_period_close_controller.dart';
import 'closed_period_page.dart';
import 'closing_pack_download.dart';

/// Closed months available to the auditor for inspection and pack download.
class AuditorClosedPeriods extends StatefulWidget {
  const AuditorClosedPeriods({super.key, this.periods, this.packs});

  final AccountantRepository? periods;
  final PaymentsPhase3Repository? packs;

  @override
  State<AuditorClosedPeriods> createState() => _AuditorClosedPeriodsState();
}

class _AuditorClosedPeriodsState extends State<AuditorClosedPeriods> {
  static const int _collapseFrom = 3;

  late Future<List<DuesPeriodItem>> _periods = _load();
  final Set<String> _submitting = {};
  bool _expanded = false;
  ValueNotifier<String?>? _view;

  @override
  void initState() {
    super.initState();
    BillingPeriodCloseController.periodsRevision.addListener(_reload);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final view = SubViewScope.maybeOf(context);
    if (view == _view) return;
    _view?.removeListener(_checkLink);
    _view = view?..addListener(_checkLink);
    _checkLink();
  }

  /// Unavailable links return to the home page without revealing whether a
  /// period exists outside this auditor's assigned sites (#1746).
  Future<void> _checkLink() async {
    final parts = _view?.value?.split('/') ?? const [];
    if (parts.length != 2 ||
        (parts.first != 'periods' && parts.first != 'finding')) {
      return;
    }
    final link = _view!.value;
    final List<DuesPeriodItem> periods;
    try {
      periods = await _periods;
    } catch (_) {
      return; // The list shows its own error and retry.
    }
    if (!mounted || _view?.value != link) return;
    if (periods.any((period) => period.id == parts.last)) return;
    _view!.value = null;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentMaterialBanner()
      ..showMaterialBanner(
        MaterialBanner(
          content: const Text(AppStrings.auditorPeriodNotFound),
          actions: [
            TextButton(
              onPressed: messenger.hideCurrentMaterialBanner,
              child: const Text(AppStrings.ok),
            ),
          ],
        ),
      );
  }

  @override
  void dispose() {
    _view?.removeListener(_checkLink);
    BillingPeriodCloseController.periodsRevision.removeListener(_reload);
    super.dispose();
  }

  // A block body: setState rejects a callback that returns the future.
  void _reload() {
    setState(() {
      _periods = _load();
    });
  }

  Future<void> _review(
    DuesPeriodItem period, {
    String status = 'REVIEWED',
    String? comment,
  }) async {
    setState(() => _submitting.add(period.id));
    try {
      await (widget.periods ?? RepositoryRegistry.accountant()).reviewPeriod(
        period.id,
        status,
        comment: comment,
      );
      if (!mounted) return;
      _reload();
      final stored = (await _periods).where((item) => item.id == period.id);
      if (!mounted) return;
      // An audit board may still need more votes: say so, never "done".
      if (stored.firstOrNull?.reviewStatus case final current?
          when current != status) {
        SpToast.info(context, AppStrings.auditorReviewVotePending);
      } else if (status == PeriodReviewStatus.reviewed.code) {
        SpToast.success(
          context,
          AppStrings.auditorReviewMarked(period.periodName),
        );
      }
    } catch (_) {
      if (!mounted) return;
      SpToast.error(context, AppStrings.auditorReviewSaveFailed);
    } finally {
      if (mounted) setState(() => _submitting.remove(period.id));
    }
  }

  Future<void> _finding(DuesPeriodItem period) async {
    String? totals;
    try {
      final summary = await (widget.periods ?? RepositoryRegistry.accountant())
          .periodSummary(period.id);
      if (summary != null) {
        totals = 'Tahakkuk: ${formatTry(summary.accrued)} · '
            'Tahsil: ${formatTry(summary.collected)} · '
            'Açık: ${formatTry(summary.outstanding)}';
      }
    } catch (_) {
      // The confirmation still works without month totals.
    }
    if (!mounted) return;
    final comment = await AppFullscreenPage.push<String>(
      context: context,
      builder: (_) => AuditorFindingPage(
        periodName: period.periodName,
        totals: totals,
      ),
    );
    if (!mounted || comment == null) return;
    await _review(
      period,
      status: PeriodReviewStatus.findingRaised.code,
      comment: comment,
    );
  }

  Future<void> _resolve(DuesPeriodItem period) async {
    final note = await AppFullscreenPage.push<String>(
      context: context,
      builder: (_) =>
          AuditorFindingPage(periodName: period.periodName, resolving: true),
    );
    if (!mounted || note == null) return;
    await _review(
      period,
      status: PeriodReviewStatus.findingResolved.code,
      comment: note,
    );
  }

  Future<List<DuesPeriodItem>> _load() async {
    final periods = await (widget.periods ?? RepositoryRegistry.accountant())
        .periods(null);
    final closed = periods
        // A locked year's months stay readable (#1815).
        .where(
          (period) =>
              period.periodStatus == DuesPeriodStatus.closed ||
              period.periodStatus == DuesPeriodStatus.locked,
        )
        .toList();
    // Newest month first; names would sort alphabetically.
    closed.sort((a, b) => b.dueDate.compareTo(a.dueDate));
    return closed;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<DuesPeriodItem>>(
    future: _periods,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return SpGuidanceCard(
          icon: Icons.error_outline,
          title: AppStrings.auditorClosedPeriodsError,
          message: AppStrings.auditorClosedPeriodsRetry,
          tone: SpTone.danger,
          action: TextButton.icon(
            onPressed: () => setState(() {
              _periods = _load();
            }),
            icon: const Icon(Icons.refresh),
            label: const Text(AppStrings.retry),
          ),
        );
      }
      if (!snapshot.hasData) return const SpSkeletonList();
      final periods = snapshot.data!;
      final canCollapse = periods.length >= _collapseFrom;
      final visiblePeriods =
          canCollapse && !_expanded ? periods.take(1).toList() : periods;
      // Every month awaiting action counts, the visible one included (#1994).
      final pendingCount = canCollapse && !_expanded
          ? periods.where((period) {
              if (period.periodStatus == DuesPeriodStatus.locked) return false;
              final status = PeriodReviewStatus.fromCode(period.reviewStatus);
              return status == PeriodReviewStatus.awaitingReview ||
                  status == PeriodReviewStatus.findingRaised;
            }).length
          : 0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                AppStrings.auditorClosedPeriods,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (pendingCount > 0)
                SpStatusBadge(
                  label: AppStrings.auditorClosedPeriodsPending(
                    pendingCount,
                  ),
                  tone: SpTone.warning,
                ),
            ],
          ),
          if (periods.isEmpty) const Text(AppStrings.auditorClosedPeriodsEmpty),
          for (final (index, period) in visiblePeriods.indexed) ...[
            if (index == 0 ||
                _year(visiblePeriods[index - 1]) != _year(period))
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  _year(period),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            Builder(
              builder: (context) {
                final reviewStatus = PeriodReviewStatus.fromCode(
                  period.reviewStatus,
                );
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: AppSpacing.sm),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.card(context),
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.sm,
                        children: [
                          SubViewPage(
                            path: 'periods/${period.id}',
                            open: () => AppFullscreenPage.push<void>(
                              context: context,
                              builder: (_) => ClosedPeriodPage(
                                period: period,
                                canRequestCorrections: false,
                                repository:
                                    widget.packs ??
                                    RepositoryRegistry.paymentsPhase3(),
                                reviewRepository:
                                    widget.periods ??
                                    RepositoryRegistry.accountant(),
                                onReviewed: () {
                                  if (mounted) _reload();
                                },
                              ),
                            ),
                            builder: (_, trigger) => testId(
                              'auditor_period_${period.id}',
                              TextButton(
                                key: Key('auditor_period_${period.id}'),
                                onPressed: trigger,
                                child: Text(period.periodName),
                              ),
                            ),
                          ),
                          SpStatusBadge(
                            label: periodReviewLabel(period.reviewStatus),
                            tone: switch (reviewStatus) {
                              PeriodReviewStatus.awaitingReview =>
                                SpTone.warning,
                              PeriodReviewStatus.findingRaised => SpTone.danger,
                              _ => SpTone.success,
                            },
                          ),
                          if (period.periodStatus == DuesPeriodStatus.locked)
                            const SpStatusBadge(
                              label: AppStrings.auditorPeriodLocked,
                              tone: SpTone.neutral,
                            ),
                          _PeriodTotals(
                            periodId: period.id,
                            packs: widget.packs,
                          ),
                        ],
                      ),
                      // Actions form one right-aligned column across months.
                      Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.sm,
                        children: [
                          testId(
                            'auditor_pack_${period.id}',
                            OutlinedButton.icon(
                              key: Key('auditor_pack_${period.id}'),
                              icon: const Icon(Icons.picture_as_pdf_outlined),
                              label: const Text('Kapanış paketi (PDF)'),
                              onPressed: () => downloadClosingPack(
                                context,
                                repository:
                                    widget.packs ??
                                    RepositoryRegistry.paymentsPhase3(),
                                periodId: period.id,
                                periodName: period.periodName,
                              ),
                            ),
                          ),
                          // A locked month can no longer be reviewed.
                          if (period.periodStatus !=
                              DuesPeriodStatus.locked) ...[
                            if (reviewStatus ==
                                    PeriodReviewStatus.awaitingReview ||
                                reviewStatus ==
                                    PeriodReviewStatus.findingResolved)
                              testId(
                                'auditor_review_${period.id}',
                                TextButton(
                                  key: Key('auditor_review_${period.id}'),
                                  onPressed: _submitting.contains(period.id)
                                      ? null
                                      : () => _review(
                                          period,
                                          status:
                                              PeriodReviewStatus.reviewed.code,
                                        ),
                                  child: const Text(
                                    AppStrings.auditorReviewMarkReviewed,
                                  ),
                                ),
                              ),
                            if (reviewStatus !=
                                PeriodReviewStatus.findingRaised)
                              SubViewPage(
                                path: 'finding/${period.id}',
                                open: () => _finding(period),
                                builder: (_, trigger) => testId(
                                  'auditor_finding_${period.id}',
                                  TextButton(
                                    key: Key('auditor_finding_${period.id}'),
                                    onPressed: _submitting.contains(period.id)
                                        ? null
                                        : trigger,
                                    child: const Text(
                                      AppStrings.auditorReviewRaiseFinding,
                                    ),
                                  ),
                                ),
                              ),
                            if (reviewStatus ==
                                PeriodReviewStatus.findingRaised)
                              testId(
                                'auditor_resolve_${period.id}',
                                TextButton(
                                  key: Key('auditor_resolve_${period.id}'),
                                  onPressed: _submitting.contains(period.id)
                                      ? null
                                      : () => _resolve(period),
                                  child: const Text(
                                    AppStrings.auditorReviewResolveFinding,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          if (canCollapse)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: SpTonalButton(
                id: 'auditor_closed_periods_toggle',
                label: _expanded
                    ? AppStrings.auditorClosedPeriodsShowLess
                    : AppStrings.auditorClosedPeriodsShowAll(periods.length),
                icon: _expanded ? Icons.expand_less : Icons.expand_more,
                tone: pendingCount > 0
                    ? SpTone.warning
                    : SpTone.neutral,
                onPressed: () => setState(() => _expanded = !_expanded),
              ),
            ),
        ],
      );
    },
  );

  static String _year(DuesPeriodItem period) => '${period.dueDate.year}';
}

/// The billed, paid and open totals of one closed month, when readable.
class _PeriodTotals extends StatefulWidget {
  const _PeriodTotals({required this.periodId, this.packs});

  final String periodId;
  final PaymentsPhase3Repository? packs;

  @override
  State<_PeriodTotals> createState() => _PeriodTotalsState();
}

class _PeriodTotalsState extends State<_PeriodTotals> {
  late final Future<List<PeriodSnapshot>> _snapshots = _load();

  Future<List<PeriodSnapshot>> _load() async =>
      (widget.packs ?? RepositoryRegistry.paymentsPhase3())
          .billingPeriodSnapshots(widget.periodId);

  @override
  Widget build(BuildContext context) => FutureBuilder<List<PeriodSnapshot>>(
    future: _snapshots,
    builder: (context, snapshot) {
      // The row stays usable without totals; the detail page reports errors.
      final snapshots = snapshot.data;
      if (snapshots == null || snapshots.isEmpty) {
        return const SizedBox.shrink();
      }
      final latest = snapshots.last;
      return Text(
        'Tahakkuk: ${formatTry(latest.accrued)} · Tahsil: ${formatTry(latest.collected)} · Açık: ${formatTry(latest.outstanding)}',
      );
    },
  );
}
