import 'finance_desk_link.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/statement_balance_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../app_fullscreen_page.dart';
import '../sp_dialog_pages.dart';
import '../step_up_prompt.dart';
import 'assembly_budget_section.dart';
import 'fiscal_year_documents.dart';
import 'statement_balance_card.dart';
import 'year_close_labels.dart';
import 'year_close_wizard.dart';

/// Year page (UX-9): the month strip, the year state, YC1–YC6 and the
/// year-end figures once the year is closed.
class FiscalYearPage extends StatefulWidget {
  const FiscalYearPage({
    super.key,
    this.repository,
    this.documents,
    this.role = UserRole.siteManager,
    this.periods,
    this.canRecordAssemblyDecision = true,
    this.security,
    this.statements,
    this.onSessionRefresh,
    this.currentUserId,
  });

  final FiscalYearRepository? repository;
  final FiscalYearDocumentRepository? documents;
  final UserRole role;
  final PaymentsPhase3Repository? periods;
  final bool canRecordAssemblyDecision;
  final AuthSecurityRepository? security;
  final StatementBalanceRepository? statements;
  final Future<void> Function()? onSessionRefresh;
  final String? currentUserId;

  /// The "Mali yıl" action of the billing periods page.
  static Widget entryButton(
    BuildContext context, {
    UserRole role = UserRole.siteManager,
    bool canRecordAssemblyDecision = true,
  }) => testId(
    'fiscal_year_open',
    TextButton(
      key: const Key('fiscal_year_open'),
      onPressed: () => AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => FiscalYearPage(
          role: role,
          canRecordAssemblyDecision:
              canRecordAssemblyDecision && role == UserRole.siteManager,
        ),
      ),
      child: const Text('Mali yıl'),
    ),
  );

  @override
  State<FiscalYearPage> createState() => _FiscalYearPageState();
}

class _FiscalYearPageState extends State<FiscalYearPage> {
  late final FiscalYearRepository _repository;
  late final PaymentsPhase3Repository _periods;
  StatementBalanceRepository? _statements;
  List<FiscalYearOverview> _years = const [];
  int? _selected;
  CloseEvaluation? _checks;
  FiscalYearSnapshot? _snapshot;
  List<AccountableManager> _managers = const [];
  final Map<String, bool> _managerReleases = {};
  List<ElectionCandidate> _candidates = const [];
  final List<ElectionCandidate> _electedManagers = [];
  final List<ElectionCandidate> _electedAuditors = [];
  List<OperatingBudget> _budgets = const [];
  AssemblyBudgetAdoption? _adoption;
  bool _loading = true;
  bool _failed = false;
  bool _permissionDenied = false;
  bool _submittingDecision = false;
  String _decisionOutcome = 'APPROVED';
  int _callNumber = 1;
  int? _handoverDays;
  String? _decisionError;
  late final TextEditingController _decisionDateController;
  late final TextEditingController _decisionNotesController;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? RepositoryRegistry.fiscalYears();
    _periods = widget.periods ?? RepositoryRegistry.paymentsPhase3();
    _statements =
        widget.statements ?? RepositoryRegistry.statementBalancesOrNull();
    final now = DateTime.now();
    final mm = now.month.toString().padLeft(2, '0');
    final dd = now.day.toString().padLeft(2, '0');
    _decisionDateController = TextEditingController(
      text: '${now.year}-$mm-$dd',
    );
    _decisionNotesController = TextEditingController();
    _load();
  }

  @override
  void dispose() {
    _decisionDateController.dispose();
    _decisionNotesController.dispose();
    super.dispose();
  }

  Future<void> _load([int? year]) async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _failed = false;
      _permissionDenied = false;
    });
    try {
      final years = await _repository.fiscalYearTimeline();
      // A running year is listed first; prefer the newest year awaiting work.
      final selected =
          year ??
          _selected ??
          (years.where((item) => item.state != 'OPEN').firstOrNull ??
                  years.firstOrNull)
              ?.year;
      final current = years.where((item) => item.year == selected).firstOrNull;
      final checks =
          current == null ||
              !current.isClosing ||
              widget.role == UserRole.auditor
          ? null
          : await _repository.yearCloseChecks(current.year);
      final snapshot = current?.snapshotVersion == null
          ? null
          : await _repository.fiscalYearSnapshot(current!.year);
      final managers =
          (current?.assemblyDecision != null ||
              (current?.isAudited == true && widget.canRecordAssemblyDecision))
          ? await _repository.accountableManagers(current!.year)
          : <AccountableManager>[];
      final candidates =
          current?.isAudited == true && widget.canRecordAssemblyDecision
          ? await _repository.electionCandidates()
          : <ElectionCandidate>[];
      final budgets =
          current?.isAudited == true && widget.canRecordAssemblyDecision
          ? await _repository.adoptableBudgets(current!.year)
          : <OperatingBudget>[];
      if (!mounted || generation != _generation) return;
      setState(() {
        _years = years;
        if (_selected != selected) {
          _managerReleases.clear();
          _electedManagers.clear();
          _electedAuditors.clear();
          _adoption = null;
        }
        _selected = selected;
        _checks = checks;
        _snapshot = snapshot;
        _managers = managers;
        _candidates = candidates;
        _budgets = budgets;
        _loading = false;
      });
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Fiscal year page request failed',
        tag: 'YearClose',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
        _permissionDenied = error is ApiFailure && error.isPermissionDenied;
      });
    }
  }

  /// Reads the year checks again without the loading spinner, so balances typed
  /// for other accounts stay on screen.
  Future<void> _refreshChecks(int year) async {
    final generation = _generation;
    try {
      final checks = await _repository.yearCloseChecks(year);
      if (!mounted || generation != _generation) return;
      setState(() => _checks = checks);
    } catch (error) {
      AppLogger.warn(
        'Fiscal year checks could not be read again',
        tag: 'YearClose',
        error: error,
      );
      if (mounted && generation == _generation) await _load(year);
    }
  }

  Future<void> _startClose(int year) async {
    await AppFullscreenPage.push<bool>(
      context: context,
      builder: (_) => YearCloseWizard(
        year: year,
        repository: _repository,
        periods: _periods,
      ),
    );
    if (mounted) await _load(year);
  }

  static DateTime? _parseIsoDate(String value) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (match == null) return null;
    final y = int.parse(match.group(1)!);
    final m = int.parse(match.group(2)!);
    final d = int.parse(match.group(3)!);
    final parsed = DateTime.tryParse(value);
    if (parsed == null ||
        parsed.year != y ||
        parsed.month != m ||
        parsed.day != d) {
      return null;
    }
    return parsed;
  }

  Future<void> _pickDecisionDate() async {
    final now = DateTime.now();
    final initial = _parseIsoDate(_decisionDateController.text.trim()) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(now) ? now : initial,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (picked == null || !mounted) return;
    final mm = picked.month.toString().padLeft(2, '0');
    final dd = picked.day.toString().padLeft(2, '0');
    setState(() {
      _decisionDateController.text = '${picked.year}-$mm-$dd';
      _decisionError = null;
    });
  }

  Future<void> _submitAssemblyDecision(int year) async {
    if (_submittingDecision) return;
    if (_managers.any(
      (manager) => !_managerReleases.containsKey(manager.userId),
    )) {
      setState(() => _decisionError = 'Her yönetici için ibra sonucunu seçin.');
      return;
    }
    if (_decisionOutcome == 'APPROVED' &&
        _managerReleases.values.contains(false)) {
      setState(
        () => _decisionError =
            'İbra reddedildiğinde yıl kilitlenemez; ret kararını seçin.',
      );
      return;
    }
    final rawDate = _decisionDateController.text.trim();
    if (_parseIsoDate(rawDate) == null) {
      setState(
        () => _decisionError = 'Geçerli bir karar tarihi girin (YYYY-AA-GG).',
      );
      return;
    }
    final revokesSelfImmediately =
        _electedManagers.isNotEmpty &&
        (_handoverDays ?? 0) == 0 &&
        (widget.currentUserId == null ||
            !_electedManagers.any((p) => p.userId == widget.currentUserId));
    if (revokesSelfImmediately) {
      final confirmed = await showSpPage<bool>(
        context: context,
        builder: (dialogContext) => SpAlertPage(
          title: const Text(AppStrings.selfRevocationWarningTitle),
          content: const Text(AppStrings.selfRevocationWarningBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text(AppStrings.cancel),
            ),
            testId(
              'confirm_self_revocation',
              FilledButton(
                key: const Key('confirm_self_revocation'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text(AppStrings.selfRevocationConfirm),
              ),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _submittingDecision = true;
      _decisionError = null;
    });
    try {
      Future<void> submit() async {
        await _repository.recordAssemblyDecision(
          year,
          outcome: _decisionOutcome,
          decidedOn: rawDate,
          callNumber: _callNumber,
          notes: _decisionNotesController.text.trim(),
          managerReleases: [
            for (final manager in _managers)
              ManagerReleaseDecision(
                userId: manager.userId,
                released: _managerReleases[manager.userId]!,
              ),
          ],
          budget: _adoption,
          election: _electedManagers.isEmpty && _electedAuditors.isEmpty
              ? null
              : AssemblyElection(
                  managerUserIds: [
                    for (final person in _electedManagers) person.userId,
                  ],
                  auditorUserIds: [
                    for (final person in _electedAuditors) person.userId,
                  ],
                  handoverDays: _handoverDays,
                ),
        );
      }

      try {
        await submit();
      } on ApiFailure catch (error) {
        if (error.code != 'STEP_UP_REQUIRED' || !mounted) rethrow;
        final verified = await showStepUpPrompt(
          context,
          reason: AppStrings.managementElectionStepUp,
          repository: widget.security,
        );
        if (!mounted) return;
        if (!verified) {
          setState(() => _submittingDecision = false);
          return;
        }
        await submit();
      }
      _decisionNotesController.clear();
      _managerReleases.clear();
      _electedManagers.clear();
      _electedAuditors.clear();
      _handoverDays = null;
      _adoption = null;
      if (!mounted) return;
      setState(() => _submittingDecision = false);
      final refresh =
          widget.onSessionRefresh ?? RepositoryRegistry.sessionRefreshOrNull();
      if (revokesSelfImmediately && refresh != null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        await refresh();
        return;
      }
      await _load(year);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submittingDecision = false;
        _decisionError = AppStrings.userErrorMessage(error);
      });
    }
  }

  Future<void> _addElectedPerson(
    List<ElectionCandidate> destination,
    String title,
  ) async {
    final selected = await showSpSelection<ElectionCandidate>(
      context: context,
      title: title,
      options: _candidates
          .where(
            (person) =>
                !_electedManagers.any((item) => item.userId == person.userId) &&
                !_electedAuditors.any((item) => item.userId == person.userId),
          )
          .toList(),
      labelOf: (person) => person.fullName,
      idOf: (person) => 'assembly_election_candidate_${person.userId}',
    );
    if (selected != null && mounted) setState(() => destination.add(selected));
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Mali yıl',
    subtitle: 'Yıl durumu ve yıl sonu kapanışı',
    maxWidth: 960,
    child: _body(context),
    actions: [
      if (widget.role == UserRole.siteManager && _documents != null)
        FiscalYearSettingsPage.entryButton(context, _documents!),
    ],
  );

  FiscalYearDocumentRepository? get _documents =>
      widget.documents ??
      (_repository is FiscalYearDocumentRepository
          ? _repository as FiscalYearDocumentRepository
          : null);

  Widget _body(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      final refresh =
          widget.onSessionRefresh ?? RepositoryRegistry.sessionRefreshOrNull();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _permissionDenied
                ? AppStrings.fiscalYearPermissionDenied
                : 'Mali yıl bilgileri yüklenemedi.',
          ),
          const SizedBox(height: 8),
          if (_permissionDenied && refresh != null)
            testId(
              'fiscal_year_refresh_session',
              TextButton(
                key: const Key('fiscal_year_refresh_session'),
                onPressed: () async {
                  Navigator.of(context).popUntil((route) => route.isFirst);
                  await refresh();
                },
                child: const Text(AppStrings.refreshSession),
              ),
            )
          else
            TextButton(onPressed: _load, child: const Text('Tekrar dene')),
        ],
      );
    }
    final year = _years.where((item) => item.year == _selected).firstOrNull;
    final signOffLocked =
        widget.role == UserRole.auditor &&
        (year == null || year.state == 'OPEN' || year.isClosing);
    const lockedSignOff = SpGuidanceCard(
      key: Key('audit_sign_off_locked'),
      icon: Icons.lock_clock_outlined,
      title: 'Denetim raporu imzası henüz açılmadı',
      message:
          'Mali yıl sona erip yıl sonu kapanışı tamamlandığında raporu burada '
          'inceleyip imzalayabilirsiniz. İmzalayan, rol, tarih ve durum '
          'raporda görünür. Kapalı ayları şimdiden finans ana sayfasından '
          'inceleyebilirsiniz.',
    );
    if (year == null) {
      return signOffLocked
          ? testId('audit_sign_off_locked', lockedSignOff)
          : SpGuidanceCard(
              icon: Icons.event_outlined,
              title: 'Henüz mali yıl yok',
              message:
                  'Mali yıl, ilk aidat dönemi oluşturulduğunda burada açık '
                  'olarak görünür ve 31 Aralık tarihinde sona erer.',
              action: FinanceDeskLink.ledger(role: widget.role),
            );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_years.length > 1)
          Wrap(
            spacing: 8,
            children: [
              for (final item in _years)
                ChoiceChip(
                  label: Text('${item.year}'),
                  selected: item.year == year.year,
                  onSelected: (_) => _load(item.year),
                ),
            ],
          ),
        const SizedBox(height: 12),
        testId(
          'fiscal_year_state',
          SpStatusBadge(
            label: '${year.year} · ${fiscalYearStateLabel(year.state)}',
            tone: year.isClosing ? SpTone.warning : SpTone.info,
          ),
        ),
        if (signOffLocked) ...[
          const SizedBox(height: 8),
          testId('audit_sign_off_locked', lockedSignOff),
        ],
        const SizedBox(height: 8),
        Text('${year.closedMonthCount}/${year.months.length} ay kapalı'),
        if (year.state == 'OPEN' || year.isClosing) ...[
          const SizedBox(height: 12),
          testId(
            'fiscal_year_prerequisites',
            SpGuidanceCard(
              key: const Key('fiscal_year_prerequisites'),
              icon: Icons.checklist_outlined,
              title: '${year.year} yıl sonu kapanışı ön koşulları',
              message:
                  '1. 12 ayın tamamı kapatılmalı.\n'
                  '2. Mali yıl 31 Aralık ${year.year} tarihinde sona ermeli.\n'
                  '3. Kapanıştan sonra denetçi raporu imzalamalı.\n'
                  '4. Genel kurul kararı Karar defterine kaydedilmeli.',
              action: FinanceDeskLink.ledger(role: widget.role),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final month in year.months)
              SpStatusBadge(
                label:
                    '${month.periodKey} · ${monthStateLabel(month.status)}'
                    '${month.reviewStatus == 'REVIEWED' ? ' · incelendi' : ''}',
                tone: month.isClosed ? SpTone.success : SpTone.neutral,
              ),
          ],
        ),
        if (_checks != null) ...[
          const SizedBox(height: 24),
          Text('Kontroller', style: Theme.of(context).textTheme.titleMedium),
          for (final check in _checks!.checks)
            Text(
              '${check.isBlocked
                  ? 'Engel'
                  : check.needsReason
                  ? 'Uyarı'
                  : 'Geçti'}: '
              '${yearCheckText(check)}',
            ),
          if (_statements != null &&
              _checks!.checks.any(
                (check) => check.checkId == 'YC3' && check.isBlocked,
              )) ...[
            const SizedBox(height: 16),
            StatementBalanceCard(
              key: ValueKey<int>(year.year),
              year: year.year,
              repository: _statements!,
              onSaved: () => _refreshChecks(year.year),
            ),
          ],
        ],
        if (_snapshot != null) ...[
          const SizedBox(height: 24),
          Text(
            'Yıl sonu özeti · v${_snapshot!.version}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text('Gelir: ${formatTry(_snapshot!.totalIncome)}'),
          Text('Gider: ${formatTry(_snapshot!.totalExpense)}'),
          Text('Yedek akçe: ${formatTry(_snapshot!.reserveBalance)}'),
          Text('Toplam borç: ${formatTry(_snapshot!.totalDebt)}'),
        ],
        if (year.snapshotVersion != null && _documents != null)
          FiscalYearDocuments(
            key: ValueKey(year.year),
            year: year.year,
            canReview: year.state == 'CLOSED',
            repository: _documents!,
            role: widget.role,
            onAuditChanged: () => _load(year.year),
          ),
        if (year.isClosing && widget.role != UserRole.auditor) ...[
          const SizedBox(height: 24),
          testId(
            'year_close_start',
            FilledButton(
              key: const Key('year_close_start'),
              onPressed: () => _startClose(year.year),
              child: const Text('Yıl sonu kapanışını başlat'),
            ),
          ),
        ],
        if (year.rejectionFlag && year.isAudited) ...[
          const SizedBox(height: 16),
          testId(
            'fiscal_year_rejected_banner',
            const SpStatusBadge(
              label: 'Genel kurul onaylamadı',
              tone: SpTone.warning,
            ),
          ),
        ],
        if (year.assemblyDecision != null) ...[
          const SizedBox(height: 12),
          testId(
            'fiscal_year_assembly_decision_summary',
            Text(
              'Karar #${year.assemblyDecision!.decisionNumber} · '
              '${year.assemblyDecision!.decidedOn} · '
              '${year.assemblyDecision!.isApproved ? 'Onaylandı' : 'Reddedildi'}',
            ),
          ),
          if (year.assemblyDecision!.adoptedBudget case final adopted?)
            AdoptedBudgetSummary(adopted: adopted),
          for (final release in year.assemblyDecision!.managerReleases)
            Text(
              '${year.releaseNames[release.userId] ?? _managers.where((manager) => manager.userId == release.userId && manager.name.isNotEmpty).firstOrNull?.name ?? release.userId} · '
              '${release.released ? 'İbra edildi' : 'İbra edilmedi'}',
            ),
        ],
        const SizedBox(height: 12),
        const Text(
          'Mali yıl sonuçları, KMK 35 hesap raporu ve yedek akçe genel kurulda '
          'numaralı bir karara bağlanır.',
        ),
        FinanceDeskLink.assembly(role: widget.role),
        if (year.isAudited && widget.canRecordAssemblyDecision) ...[
          const SizedBox(height: 24),
          Text(
            'Genel kurul kararı',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              testId(
                'assembly_decision_approve',
                ChoiceChip(
                  key: const Key('assembly_decision_approve'),
                  label: const Text('Onayla ve kilitle (Y4)'),
                  selected: _decisionOutcome == 'APPROVED',
                  onSelected: (_) =>
                      setState(() => _decisionOutcome = 'APPROVED'),
                ),
              ),
              testId(
                'assembly_decision_reject',
                ChoiceChip(
                  key: const Key('assembly_decision_reject'),
                  label: const Text('Reddet (Y6)'),
                  selected: _decisionOutcome == 'REJECTED',
                  onSelected: (_) =>
                      setState(() => _decisionOutcome = 'REJECTED'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('1. Çağrı'),
                selected: _callNumber == 1,
                onSelected: (_) => setState(() => _callNumber = 1),
              ),
              ChoiceChip(
                label: const Text('2. Çağrı'),
                selected: _callNumber == 2,
                onSelected: (_) => setState(() => _callNumber = 2),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final manager in _managers) ...[
            Text('${manager.name} — ibra'),
            Wrap(
              spacing: 8,
              children: [
                testId(
                  'assembly_release_${manager.userId}_yes',
                  ChoiceChip(
                    key: Key('assembly_release_${manager.userId}_yes'),
                    label: const Text('İbra edildi'),
                    selected: _managerReleases[manager.userId] == true,
                    onSelected: (_) =>
                        setState(() => _managerReleases[manager.userId] = true),
                  ),
                ),
                testId(
                  'assembly_release_${manager.userId}_no',
                  ChoiceChip(
                    key: Key('assembly_release_${manager.userId}_no'),
                    label: const Text('İbra edilmedi'),
                    selected: _managerReleases[manager.userId] == false,
                    onSelected: (_) => setState(
                      () => _managerReleases[manager.userId] = false,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          const Text('Seçilen yönetici ve denetçi'),
          for (final person in _electedManagers)
            InputChip(
              label: Text('Yönetici: ${person.fullName}'),
              onDeleted: () => setState(() => _electedManagers.remove(person)),
            ),
          testId(
            'assembly_add_manager',
            TextButton(
              key: const Key('assembly_add_manager'),
              onPressed: () =>
                  _addElectedPerson(_electedManagers, 'Yönetici seç'),
              child: const Text('Yönetici ekle'),
            ),
          ),
          if (_electedManagers.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text(AppStrings.handoverOverlapLabel),
            Wrap(
              spacing: 8,
              children: [
                for (final (days, label) in const [
                  (null, AppStrings.handoverImmediate),
                  (7, AppStrings.handoverSevenDays),
                  (14, AppStrings.handoverFourteenDays),
                ])
                  testId(
                    'assembly_handover_days_${days ?? 0}',
                    ChoiceChip(
                      key: Key('assembly_handover_days_${days ?? 0}'),
                      label: Text(label),
                      selected: _handoverDays == days,
                      onSelected: (_) => setState(() => _handoverDays = days),
                    ),
                  ),
              ],
            ),
          ],
          for (final person in _electedAuditors)
            InputChip(
              label: Text('Denetçi: ${person.fullName}'),
              onDeleted: () => setState(() => _electedAuditors.remove(person)),
            ),
          testId(
            'assembly_add_auditor',
            TextButton(
              key: const Key('assembly_add_auditor'),
              onPressed: () =>
                  _addElectedPerson(_electedAuditors, 'Denetçi seç'),
              child: const Text('Denetçi ekle'),
            ),
          ),
          AssemblyBudgetSection(
            budgets: _budgets,
            adoption: _adoption,
            onChanged: (adoption) => setState(() => _adoption = adoption),
          ),
          testId(
            'assembly_decision_date',
            TextField(
              key: const Key('assembly_decision_date'),
              controller: _decisionDateController,
              decoration: InputDecoration(
                labelText: 'Karar tarihi (YYYY-AA-GG)',
                suffixIcon: IconButton(
                  tooltip: 'Tarih seç',
                  onPressed: _pickDecisionDate,
                  icon: const Icon(Icons.calendar_today_outlined),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          testId(
            'assembly_decision_notes',
            TextField(
              key: const Key('assembly_decision_notes'),
              controller: _decisionNotesController,
              decoration: const InputDecoration(
                labelText: 'Karar notu (isteğe bağlı)',
              ),
            ),
          ),
          if (_decisionError != null) ...[
            const SizedBox(height: 8),
            Text(
              _decisionError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 12),
          testId(
            'assembly_decision_submit',
            FilledButton(
              key: const Key('assembly_decision_submit'),
              onPressed: _submittingDecision
                  ? null
                  : () => _submitAssemblyDecision(year.year),
              child: const Text('Kararı kaydet'),
            ),
          ),
        ],
      ],
    );
  }
}
