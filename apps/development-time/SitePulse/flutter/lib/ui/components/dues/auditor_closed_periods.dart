import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_skeleton.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../../design_system/sp_feedback.dart';
import '../../navigation/sub_view.dart';
import '../app_fullscreen_page.dart';
import 'auditor_finding_page.dart';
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
  late Future<List<DuesPeriodItem>> _periods = _load();
  final Set<String> _submitting = {};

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
      // A block body: setState rejects a callback that returns the future.
      setState(() {
        _periods = _load();
      });
      if (status == PeriodReviewStatus.reviewed.code) {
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
    final comment = await AppFullscreenPage.push<String>(
      context: context,
      builder: (_) => AuditorFindingPage(periodName: period.periodName),
    );
    if (!mounted || comment == null) return;
    await _review(
      period,
      status: PeriodReviewStatus.findingRaised.code,
      comment: comment,
    );
  }

  Future<List<DuesPeriodItem>> _load() async {
    final periods = await (widget.periods ?? RepositoryRegistry.accountant())
        .periods(null);
    final closed = periods
        .where((period) => period.periodStatus == DuesPeriodStatus.closed)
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
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppStrings.auditorClosedPeriods,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (periods.isEmpty) const Text(AppStrings.auditorClosedPeriodsEmpty),
          for (final period in periods)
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
                                  if (!mounted) return;
                                  setState(() {
                                    _periods = _load();
                                  });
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
                            IconButton(
                              key: Key('auditor_pack_${period.id}'),
                              tooltip: 'Kapanış paketi (PDF)',
                              icon: const Icon(Icons.picture_as_pdf_outlined),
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
                          if (reviewStatus != PeriodReviewStatus.findingRaised)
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
                          if (reviewStatus == PeriodReviewStatus.findingRaised)
                            testId(
                              'auditor_resolve_${period.id}',
                              TextButton(
                                key: Key('auditor_resolve_${period.id}'),
                                onPressed: _submitting.contains(period.id)
                                    ? null
                                    : () => _review(
                                        period,
                                        status: PeriodReviewStatus
                                            .findingResolved
                                            .code,
                                      ),
                                child: const Text(
                                  AppStrings.auditorReviewResolveFinding,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      );
    },
  );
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
  late final Future<DuesPeriodCollection> _collection = _load();

  Future<DuesPeriodCollection> _load() async =>
      (widget.packs ?? RepositoryRegistry.paymentsPhase3())
          .billingPeriodCollection(widget.periodId);

  @override
  Widget build(BuildContext context) => FutureBuilder<DuesPeriodCollection>(
    future: _collection,
    builder: (context, snapshot) {
      // The row stays usable without totals; the detail page reports errors.
      final totals = snapshot.data;
      if (totals == null) return const SizedBox.shrink();
      return Text(
        'Tahakkuk: ${formatTry(totals.accrued)} · Tahsil: ${formatTry(totals.collectedByClose + totals.collectedAfterClose)} · Açık: ${formatTry(totals.currentOutstanding)}',
      );
    },
  );
}
