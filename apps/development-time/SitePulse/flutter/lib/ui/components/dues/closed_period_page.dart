import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse/l10n/governance_strings.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:sitepulse_domain/domain/models/correction_guidance.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart'
    show PeriodReopenRequest, ReopenImpact;
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';
import 'package:sitepulse/repository_registry.dart';

import '../../../testing/test_id.dart';
import '../../features/dues_governance/view_models/accrual_corrections_view_model.dart';
import '../../features/dues_governance/views/bulk_tariff_correction_page.dart';
import '../../features/dues_governance/views/request_accrual_correction_page.dart';
import '../../payments/resident_statement_page.dart';
import 'closed_period_figures_card.dart';
import '../app_fullscreen_page.dart';
import '../audit_labels.dart';
import '../sp_dialog_pages.dart';
import 'dues_period_pages.dart';
import '../money_breakdown_card.dart';
import 'dues_reopen_refusal.dart';
import 'reopen_status_widgets.dart';
import 'auditor_finding_page.dart';
import 'closing_history_entry.dart';
import 'correction_guidance_sheet.dart';

class ClosedPeriodController extends ChangeNotifier {
  ClosedPeriodController(this.repository, this.periodId);
  final PaymentsPhase3Repository repository;
  final String periodId;
  List<PeriodSnapshot>? snapshots;
  DuesPeriodCollection? collection;
  bool failed = false;
  bool loading = false;
  bool _disposed = false;

  Future<void> load() async {
    loading = true;
    failed = false;
    notifyListeners();
    try {
      final results = await Future.wait<Object>([
        repository.billingPeriodSnapshots(periodId),
        repository.billingPeriodCollection(periodId),
      ]);
      if (_disposed) return;
      snapshots = results[0] as List<PeriodSnapshot>;
      collection = results[1] as DuesPeriodCollection;
    } catch (error, stackTrace) {
      if (_disposed) return;
      AppLogger.warn(
        'Closed period details request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      failed = true;
    } finally {
      if (!_disposed) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class ClosedPeriodPage extends StatelessWidget {
  const ClosedPeriodPage({
    super.key,
    required this.period,
    required this.repository,
    this.fiscalYearLocked = false,
    this.canRequestCorrections = true,
    this.accrualCorrectionRepository,
    this.personRepository,
    this.reviewRepository,
    this.onReviewed,
  });
  final DuesPeriodItem period;
  final PaymentsPhase3Repository repository;
  final bool fiscalYearLocked;
  final bool canRequestCorrections;
  final AccrualCorrectionRepository? accrualCorrectionRepository;
  final PersonRepository? personRepository;

  /// Set only for the auditor: adds the review and finding actions.
  final AccountantRepository? reviewRepository;
  final VoidCallback? onReviewed;

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Kapalı dönem',
    subtitle: period.periodName,
    child: ClosedPeriodDetails(
      period: period,
      repository: repository,
      fiscalYearLocked: fiscalYearLocked,
      canRequestCorrections: canRequestCorrections,
      accrualCorrectionRepository: accrualCorrectionRepository,
      personRepository: personRepository,
      reviewRepository: reviewRepository,
      onReviewed: onReviewed,
    ),
  );
}

/// The closing record, review state, history and closing packs of one month.
class ClosedPeriodDetails extends StatefulWidget {
  const ClosedPeriodDetails({
    super.key,
    required this.period,
    required this.repository,
    this.fiscalYearLocked = false,
    this.canRequestCorrections = true,
    this.accountant = false,
    this.accrualCorrectionRepository,
    this.personRepository,
    this.residentsRepository,
    this.statementRepository,
    this.reviewRepository,
    this.onReviewed,
  });
  final DuesPeriodItem period;
  final PaymentsPhase3Repository repository;
  final bool fiscalYearLocked;
  final bool canRequestCorrections;

  /// The accountant may ask for a reopen (PeriodClose) from this screen.
  final bool accountant;
  final AccrualCorrectionRepository? accrualCorrectionRepository;
  final PersonRepository? personRepository;
  final ResidentsRepository? residentsRepository;
  final PaymentsPhase2Repository? statementRepository;

  /// Set only for the auditor: adds the review and finding actions.
  final AccountantRepository? reviewRepository;
  final VoidCallback? onReviewed;

  @override
  State<ClosedPeriodDetails> createState() => _ClosedPeriodDetailsState();
}

class _ClosedPeriodDetailsState extends State<ClosedPeriodDetails> {
  late final ClosedPeriodController controller;
  final _historyKey = GlobalKey();
  late String _reviewStatus = widget.period.reviewStatus;
  bool _submitting = false;
  List<PeriodReopenRequest> _pendingReopens = const [];

  List<PeriodReopenRequest> _decidedReopens = const [];

  Future<void> _loadPendingReopens() async {
    if (!widget.accountant) return;
    try {
      final all = await widget.repository.periodReopenRequests();
      if (mounted) {
        setState(() {
          _pendingReopens = all.where((r) => r.isPending).toList();
          _decidedReopens = all.where((r) => !r.isPending).toList();
        });
      }
    } catch (error, stackTrace) {
      // The server still refuses a second request.
      AppLogger.warn(
        'Pending reopen requests request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  List<AccrualCorrection> _pendingCorrections = const [];

  /// Corrections of this month that still wait for a decision (#1781).
  Future<void> _loadPendingCorrections() async {
    if (!widget.accountant) return;
    try {
      final repository =
          widget.accrualCorrectionRepository ??
          RepositoryRegistry.accrualCorrections();
      final all = await repository.listCorrections();
      if (!mounted) return;
      setState(() {
        _pendingCorrections = [
          for (final c in all)
            if (c.status == 'PENDING' && c.period == widget.period.periodName)
              c,
        ];
      });
    } catch (error, stackTrace) {
      // The month stays readable; the corrections tab lists them too.
      AppLogger.warn(
        'Pending corrections request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _withdrawReopen(PeriodReopenRequest request) async {
    try {
      await widget.repository.withdrawBillingPeriodReopen(request.id);
      if (!mounted) return;
      SpToast.success(context, 'Talep geri çekildi.');
      await _loadPendingReopens();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Reopen request withdrawal failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) SpToast.error(context, 'Talep geri çekilemedi.');
    }
  }

  Future<void> _review(PeriodReviewStatus status, {String? comment}) async {
    final repository = widget.reviewRepository!;
    setState(() => _submitting = true);
    try {
      await repository.reviewPeriod(
        widget.period.id,
        status.code,
        comment: comment,
      );
      widget.onReviewed?.call();
      // An audit board may still need more votes, so read the stored status.
      final periods = await repository.periods(null);
      if (!mounted) return;
      final stored = periods.where((item) => item.id == widget.period.id);
      setState(() {
        _reviewStatus = stored.firstOrNull?.reviewStatus ?? _reviewStatus;
      });
      if (_reviewStatus != status.code) {
        SpToast.info(context, AppStrings.auditorReviewVotePending);
      } else if (status == PeriodReviewStatus.reviewed) {
        SpToast.success(
          context,
          AppStrings.auditorReviewMarked(widget.period.periodName),
        );
      }
      await controller.load();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Closed period review failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) SpToast.error(context, AppStrings.auditorReviewSaveFailed);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String? _findingTotals() {
    final live = controller.collection;
    if (live == null) return null;
    return 'Tahakkuk: ${formatTry(live.accrued)} · '
        'Tahsilat: ${formatTry(live.collectedByClose + live.collectedAfterClose)} · '
        'Açık: ${formatTry(live.currentOutstanding)}';
  }

  Future<void> _finding() async {
    final comment = await AppFullscreenPage.push<String>(
      context: context,
      builder: (_) => AuditorFindingPage(
        periodName: widget.period.periodName,
        totals: _findingTotals(),
      ),
    );
    if (!mounted || comment == null) return;
    await _review(PeriodReviewStatus.findingRaised, comment: comment);
  }

  Future<void> _resolve() async {
    final note = await AppFullscreenPage.push<String>(
      context: context,
      builder: (_) => AuditorFindingPage(
        periodName: widget.period.periodName,
        resolving: true,
      ),
    );
    if (!mounted || note == null) return;
    await _review(PeriodReviewStatus.findingResolved, comment: note);
  }

  Widget _reviewActions() {
    final status = PeriodReviewStatus.fromCode(_reviewStatus);
    Widget button(String id, String label, VoidCallback onPressed) => testId(
      id,
      OutlinedButton(
        key: Key(id),
        onPressed: _submitting ? null : onPressed,
        child: Text(label),
      ),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (status == PeriodReviewStatus.awaitingReview ||
            status == PeriodReviewStatus.findingResolved)
          button(
            'closed_period_review',
            AppStrings.auditorReviewMarkReviewed,
            () => _review(PeriodReviewStatus.reviewed),
          ),
        if (status != PeriodReviewStatus.findingRaised)
          button(
            'closed_period_raise_finding',
            '${AppStrings.auditorReviewRaiseFinding} · '
                '${widget.period.periodName}',
            _finding,
          ),
        if (status == PeriodReviewStatus.findingRaised)
          button(
            'closed_period_resolve_finding',
            AppStrings.auditorReviewResolveFinding,
            _resolve,
          ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    controller = ClosedPeriodController(widget.repository, widget.period.id)
      ..load();
    _loadPendingReopens();
    _loadPendingCorrections();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (controller.loading) {
        return const Center(child: CircularProgressIndicator());
      }
      if (controller.failed) {
        return Column(
          children: [
            const Text('Dönem bilgileri yüklenemedi.'),
            TextButton(
              onPressed: controller.load,
              child: const Text('Tekrar dene'),
            ),
          ],
        );
      }
      final snapshots = controller.snapshots ?? [];
      if (snapshots.isEmpty) return const Text('Kapanış kaydı bulunamadı.');
      final latest = snapshots.last;
      final live = controller.collection!;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () {
                  final target = _historyKey.currentContext;
                  if (target != null) Scrollable.ensureVisible(target);
                },
                icon: const Icon(Icons.history),
                label: const Text('Kapanış geçmişine git'),
              ),
              testId(
                'closed_period_correction_paths',
                OutlinedButton.icon(
                  key: const Key('closed_period_correction_paths'),
                  onPressed: () => _openCorrectionGuidance(context),
                  icon: const Icon(Icons.build_outlined),
                  label: const Text('Düzeltme yollarını gör'),
                ),
              ),
              if (widget.accountant &&
                  widget.period.status == 'CLOSED' &&
                  !widget.fiscalYearLocked)
                ReopenRequestStatus(
                  periodId: widget.period.id,
                  pending: _pendingReopens,
                  decided: _decidedReopens,
                  onRequest: _requestReopen,
                  onWithdraw: _withdrawReopen,
                ),
            ],
          ),
          Text(
            'Kapanış kaydı · v${latest.version}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(
            'Kapatan: ${accessActorLabel(latest.closedBy)} · ${DateFormat('dd.MM.yyyy HH:mm').format(latest.closedAtLocal ?? latest.closedAt.toLocal())}',
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 32,
            runSpacing: 16,
            children: [
              ClosedPeriodFiguresCard(
                heading: 'Kapanışta (sabit)',
                rows: [
                  ('Tahakkuk', formatTry(latest.accrued)),
                  if ((latest.lateFees ?? Decimal.zero) > Decimal.zero) ...[
                    ('Aidat', formatTry(latest.accrued - latest.lateFees!)),
                    ('Gecikme bedeli', formatTry(latest.lateFees!)),
                  ],
                  ('Tahsilat', formatTry(latest.collected)),
                  ('Açık', formatTry(latest.outstanding)),
                  ('Düzeltme', formatTry(latest.corrections)),
                ],
              ),
              ClosedPeriodFiguresCard(
                heading: 'Kapanıştan sonra tahsil edilen (güncel)',
                rows: [
                  ('Tahsilat', formatTry(live.collectedAfterClose)),
                  (
                    'Tahsil edilen gecikme bedeli',
                    formatTry(live.lateFeesAfterClose),
                  ),
                  (
                    'Tahakkuk eden gecikme bedeli (net)',
                    formatTry(live.chargedLateFeesAfterClose),
                  ),
                  ('Düzeltme', formatTry(live.correctionsAfterClose)),
                  ('Bugün açık', formatTry(live.currentOutstanding)),
                ],
              ),
            ],
          ),
          if ((latest.lateFees ?? Decimal.zero) > Decimal.zero) ...[
            const SizedBox(height: 8),
            testId(
              'closed_period_late_fee_note',
              const Text(
                'Gecikme bedeli deftere oluştuğu günün tarihiyle işlenir; ay '
                'bittikten sonra oluşan bedel bu ayın mizanında yer almaz.',
              ),
            ),
          ],
          if (_pendingCorrections.isNotEmpty) ...[
            const SizedBox(height: 16),
            testId(
              'closed_period_pending_corrections',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Onay bekleyen düzeltme: ${_pendingCorrections.length}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final c in _pendingCorrections)
                    Text(
                      [
                        if (c.unitLabel.isNotEmpty) c.unitLabel,
                        c.kindLabelTr,
                        if (c.amount > Decimal.zero) formatTry(c.amount),
                      ].join(' · '),
                    ),
                ],
              ),
            ),
          ],
          if (live.perUnit.isNotEmpty || live.unchargedUnits.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              'Daire bazında (güncel)',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            for (final unit in live.perUnit)
              MoneyBreakdownCard(
                title: unit.unitLabel,
                amountLabel: 'Açık',
                amount: formatTry(unit.outstanding),
                highlight: unit.outstanding > Decimal.zero,
                values: [
                  ('Tahakkuk', formatTry(unit.accrued)),
                  ('Gecikme bedeli', formatTry(unit.lateFees)),
                  ('Ödenen', formatTry(unit.collected)),
                ],
                onTap: () => _openUnitHistory(unit),
              ),
            for (final label in live.unchargedUnits)
              Text('$label · Tahakkuk yok'),
          ],
          const SizedBox(height: 24),
          Text('İnceleme', style: Theme.of(context).textTheme.titleLarge),
          Text(periodReviewLabel(_reviewStatus)),
          if (live.latestReview case final review?
              when review.status == _reviewStatus &&
                  review.status != PeriodReviewStatus.findingRaised.code)
            testId(
              'closed_period_reviewer',
              Text(
                [
                  '${review.status == PeriodReviewStatus.findingResolved.code ? GovernanceStrings.reviewResolvedBy : GovernanceStrings.reviewReviewedBy}: ${review.authorName}',
                  DateFormat('dd.MM.yyyy HH:mm')
                      .format(review.recordedAt.toLocal()),
                  ?review.comment,
                ].join(' · '),
              ),
            ),
          // A locked month is read only.
          if (widget.reviewRepository != null &&
              widget.period.status != 'LOCKED')
            _reviewActions(),
          if (live.finding case final finding?)
            testId(
              'closed_period_finding',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Bulgu: ${finding.comment}'),
                  Text(
                    'Bildiren: ${finding.authorName} · ${DateFormat('dd.MM.yyyy HH:mm').format(finding.recordedAt.toLocal())}',
                  ),
                ],
              ),
            ),
          const SizedBox(height: 24),
          Text(
            'Kapanış geçmişi',
            key: _historyKey,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (var i = snapshots.length - 1; i >= 0; i--)
            ClosingHistoryEntry(
              current: snapshots[i],
              previous: i > 0 ? snapshots[i - 1] : null,
              periodId: widget.period.id,
              periodName: widget.period.periodName,
              repository: widget.repository,
            ),
        ],
      );
    },
  );

  Future<void> _openCorrectionGuidance(BuildContext context) async {
    final live = controller.collection;
    final ctx = ClosedDebtContext(
      periodClosed: true,
      fiscalYearLocked:
          widget.fiscalYearLocked ||
          widget.period.status.toUpperCase() == 'LOCKED',
      hasOpenMonth: true,
      debtStatus: ClosedDebtStatus.pending,
      paidTotal: live?.collectedAfterClose ?? Decimal.zero,
      unpaidLateFee: live?.lateFeesAfterClose ?? Decimal.zero,
      isOperationalDues: true,
    );
    await AppFullscreenPage.push<void>(
      context: context,
      builder: (_) => AppFullscreenPage(
        title: '${widget.period.periodName} · Düzeltme yolları',
        child: CorrectionGuidanceSheet(
          periodName: widget.period.periodName,
          debtContext: ctx,
          accountant: widget.accountant,
          onSelectPath: widget.canRequestCorrections
              ? (path) => _selectCorrectionPath(context, path)
              : null,
        ),
      ),
    );
  }

  void _selectCorrectionPath(BuildContext context, CorrectionPath path) {
    Navigator.of(context).pop();
    if (path == CorrectionPath.cr1DebtCorrection ||
        path == CorrectionPath.cr3ResponsibilityTransfer) {
      final vm = AccrualCorrectionsViewModel(
        repository:
            widget.accrualCorrectionRepository ??
            RepositoryRegistry.accrualCorrections(),
        siteId: widget.period.siteId,
      );
      AppFullscreenPage.push<AccrualCorrection>(
        context: context,
        builder: (_) => RequestAccrualCorrectionPage(
          viewModel: vm,
          personRepository: _resolvePersonRepository(),
          initialKind: path == CorrectionPath.cr3ResponsibilityTransfer
              ? AccrualCorrectionKind.responsibilityTransfer
              : AccrualCorrectionKind.creditNote,
        ),
      ).whenComplete(() {
        vm.dispose();
        _loadPendingCorrections();
      });
      return;
    }
    if (path == CorrectionPath.ec6BulkTariffCorrection) {
      final vm = AccrualCorrectionsViewModel(
        repository:
            widget.accrualCorrectionRepository ??
            RepositoryRegistry.accrualCorrections(),
        siteId: widget.period.siteId,
      );
      AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => BulkTariffCorrectionPage(
          viewModel: vm,
          initialPeriodId: widget.period.id,
        ),
      ).whenComplete(() {
        vm.dispose();
        _loadPendingCorrections();
      });
      return;
    }
  }

  Future<void> _requestReopen() async {
    ReopenImpact? impact;
    try {
      impact = await widget.repository.reopenImpact(
        widget.period.id,
        includeLaterMonths: true,
      );
    } catch (error, stackTrace) {
      // The request form still works without the preview.
      AppLogger.warn(
        'Reopen impact preview failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (!mounted) return;
    final choice = await showSpPage<DuesReopenChoice>(
      context: context,
      builder: (_) => DuesReopenReasonPage(
        periodId: widget.period.id,
        periodName: widget.period.periodName,
        impact: impact,
      ),
    );
    if (choice == null || !mounted) return;
    Future<RefusableResult> send(bool together) async {
      try {
        if (together) {
          await widget.repository.requestBillingPeriodReopenWithLaterMonths(
            widget.period.id,
            choice.reason,
          );
        } else {
          await widget.repository.requestBillingPeriodReopen(
            widget.period.id,
            choice.reason,
          );
        }
        return (ok: true, refusal: null);
      } catch (error, stackTrace) {
        AppLogger.warn(
          'Accountant reopen request failed',
          tag: 'DuesPeriods',
          error: error,
          stackTrace: stackTrace,
        );
        return (
          ok: false,
          // period-refusal: shown by dues_reopen_refusal.dart
          refusal: PeriodRefusalCatalogue.parseCode(error.toString()),
        );
      }
    }

    Future<void> sent() async {
      if (!mounted) return;
      SpToast.success(
        context,
        'Yeniden açma isteği gönderildi; karar denetçiye, denetçi yoksa site yöneticisine düşer.',
      );
      await _loadPendingReopens();
    }

    final result = await send(choice.includeLaterMonths);
    if (!mounted) return;
    if (result.ok) return sent();
    showReopenRefusal(
      context,
      code: result.refusal,
      requestTogether: () => send(true),
      onTogetherSucceeded: sent,
    );
  }

  Future<void> _openUnitHistory(PeriodUnitCollection unit) async {
    try {
      final residents =
          widget.residentsRepository ?? RepositoryRegistry.residents();
      final units = await residents.homeOwners(widget.period.siteId);
      final match = units
          .where((h) => unitLabel(h.block, h.unitNo) == unit.unitLabel)
          .firstOrNull;
      if (!mounted) return;
      if (match == null) {
        SpToast.info(context, 'Bu dairenin hesap geçmişi bulunamadı.');
        return;
      }
      await AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => ResidentStatementPage(
          unitId: match.unitId,
          subtitle: unit.unitLabel,
          repository: widget.statementRepository,
          staffView: true,
          readOnlyRole: widget.accountant,
        ),
      );
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Failed to open unit history from closed period',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) SpToast.error(context, 'Daire geçmişi açılamadı.');
    }
  }

  PersonRepository? _resolvePersonRepository() {
    if (widget.personRepository != null) return widget.personRepository;
    try {
      return RepositoryRegistry.person();
    } catch (_) {
      return null;
    }
  }
}

/// Turkish words for a period's review status code.
String periodReviewLabel(String status) => switch (status) {
  'REVIEWED' => 'İncelendi',
  'FINDING_RAISED' => 'Bulgu bildirildi',
  'FINDING_RESOLVED' => 'Bulgu çözüldü',
  'AWAITING_REVIEW' => 'İnceleme bekliyor',
  _ => 'İnceleme durumu bilinmiyor',
};
