import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse_domain/domain/repositories/management_term_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../app_fullscreen_page.dart';
import '../sp_dialog_pages.dart';
import '../step_up_prompt.dart';
import 'handover_notice.dart';
import '../tr_formats.dart';
import '../read_only_settings.dart';

/// Who manages and audits the site and since when; the manager records the
/// assembly's election from the decisions book (TM-2, TM-7, TM-12).
class ManagementTermsPage extends StatefulWidget {
  const ManagementTermsPage({
    super.key,
    required this.repository,
    this.canManage = false,
    this.security,
    this.onSessionRefresh,
    this.currentUserId,
  });

  final ManagementTermRepository repository;
  final bool canManage;
  final AuthSecurityRepository? security;
  final Future<void> Function()? onSessionRefresh;
  final String? currentUserId;

  @override
  State<ManagementTermsPage> createState() => _ManagementTermsPageState();
}

class _ManagementTermsPageState extends State<ManagementTermsPage> {
  ManagementOverview? _overview;
  ElectionOptions? _options;
  ElectionDecision? _decision;
  final List<ElectionCandidate> _managers = [];
  final List<ElectionCandidate> _auditors = [];
  int? _handoverDays;
  bool _failed = false;
  bool _saving = false;
  String? _error;
  int? _planMonth;
  final _planArticle = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _planArticle.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final overview = await widget.repository.overview();
      final options = widget.canManage
          ? await widget.repository.electionOptions()
          : null;
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _options = options;
        _planMonth = overview.planMonth;
        _planArticle.text = overview.planArticle ?? '';
      });
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Management terms page request failed',
        tag: 'Management',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Runs [action], asking for the password once when the server wants it.
  Future<void> _save(
    Future<void> Function() action, {
    String stepUpReason = AppStrings.managementElectionStepUp,
  }) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      try {
        await action();
      } on ApiFailure catch (error) {
        if (error.code != 'STEP_UP_REQUIRED' || !mounted) rethrow;
        final verified = await showStepUpPrompt(
          context,
          reason: stepUpReason,
          repository: widget.security,
        );
        if (!verified) return;
        await action();
      }
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _error = AppStrings.userErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _record() async {
    final currentUserId =
        widget.currentUserId ?? RepositoryRegistry.currentUserIdOrNull();
    final revokesSelfImmediately =
        _managers.isNotEmpty &&
        (_handoverDays ?? 0) == 0 &&
        (currentUserId == null ||
            !_managers.any((p) => p.userId == currentUserId));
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
    var saved = false;
    await _save(() async {
      await widget.repository.recordElection(
        decisionId: _decision!.id,
        managerUserIds: [for (final person in _managers) person.userId],
        auditorUserIds: [for (final person in _auditors) person.userId],
        handoverDays: _handoverDays,
      );
      saved = true;
      _decision = null;
      _managers.clear();
      _auditors.clear();
      _handoverDays = null;
    });
    if (saved && revokesSelfImmediately && mounted) {
      final refresh =
          widget.onSessionRefresh ?? RepositoryRegistry.sessionRefreshOrNull();
      if (refresh != null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        await refresh();
      }
    }
  }

  bool _hasActiveHandoverOverlap(ManagementOverview overview) {
    final parsedSiteToday = overview.siteToday != null
        ? DateTime.tryParse(overview.siteToday!)
        : null;
    final now = DateTime.now();
    final today = parsedSiteToday ?? DateTime(now.year, now.month, now.day);
    final hasIncomingOpen = overview.terms.any(
      (term) => term.isManager && term.endsBefore == null,
    );
    if (!hasIncomingOpen) return false;
    if (widget.currentUserId != null &&
        !overview.terms.any(
          (term) =>
              term.isManager &&
              term.userId == widget.currentUserId &&
              term.endsBefore == null,
        )) {
      return false;
    }
    return overview.terms.any((term) {
      if (!term.isManager || term.endsBefore == null) return false;
      final end = DateTime.tryParse(term.endsBefore!);
      return end != null && end.isAfter(today);
    });
  }

  Future<void> _pickDecision() async {
    final picked = await showSpSelection<ElectionDecision>(
      context: context,
      title: AppStrings.managementElectionDecision,
      options: _eligibleDecisions,
      labelOf: _decisionLabel,
      selected: _decision,
      idOf: (decision) => 'election_decision_${decision.id}',
    );
    if (picked != null && mounted) setState(() => _decision = picked);
  }

  List<ElectionDecision> get _eligibleDecisions {
    final roles = <String>{
      if (_managers.isNotEmpty) 'SITE_MANAGER',
      if (_auditors.isNotEmpty) 'AUDITOR',
    };
    return _options!.decisions.where((decision) {
      if (roles.isEmpty) return true;
      return !_overview!.terms.any(
        (term) =>
            roles.contains(term.role) &&
            term.startsOn.compareTo(decision.decidedOn) >= 0,
      );
    }).toList();
  }

  void _clearIneligibleDecision() {
    if (_decision != null && !_eligibleDecisions.contains(_decision)) {
      _decision = null;
    }
  }

  Future<void> _pickPlanMonth() async {
    final month = await showSpSelection<int>(
      context: context,
      title: 'Genel kurul ayı',
      options: List.generate(13, (index) => index),
      labelOf: (value) => value == 0 ? 'Yasal varsayılan' : '$value. ay',
      selected: _planMonth ?? 0,
      idOf: (value) => 'assembly_plan_month_$value',
    );
    if (month != null && mounted)
      setState(() => _planMonth = month == 0 ? null : month);
  }

  Future<void> _saveSchedule() async {
    final article = _planArticle.text.trim();
    if (_planMonth != null && article.isEmpty) {
      setState(() => _error = 'Yönetim planı maddesini girin.');
      return;
    }
    await _save(
      () => widget.repository.setAssemblySchedule(
        month: _planMonth,
        article: _planMonth == null ? null : article,
      ),
    );
  }

  Future<void> _addPerson(List<ElectionCandidate> chosen, String title) async {
    final picked = await showSpSelection<ElectionCandidate>(
      context: context,
      title: title,
      options: [
        for (final person in _options!.candidates)
          if (!chosen.contains(person)) person,
      ],
      labelOf: (person) => person.fullName,
      idOf: (person) => 'election_candidate_${person.userId}',
    );
    if (picked != null && mounted) {
      setState(() {
        chosen.add(picked);
        _clearIneligibleDecision();
      });
    }
  }

  static String _decisionLabel(ElectionDecision decision) =>
      'Karar No ${decision.number} · ${decision.decidedOn} · ${decision.title}';

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: AppStrings.managementTermsTitle,
    subtitle: AppStrings.managementTermsSubtitle,
    maxWidth: 960,
    child: _body(context),
  );

  Widget _body(BuildContext context) {
    if (_failed) {
      return Column(
        children: [
          const Text(AppStrings.managementTermsError),
          TextButton(onPressed: _load, child: const Text(AppStrings.retry)),
        ],
      );
    }
    final overview = _overview;
    if (overview == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final headline = Theme.of(context).textTheme.titleMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HandoverNotice(overview: overview),
        if (!widget.canManage) ...[
          const ReadOnlyBadge(),
          const SizedBox(height: 8),
        ],
        if (overview.assemblyOverdue)
          const SpStatusBadge(
            label: AppStrings.managementAssemblyOverdue,
            tone: SpTone.warning,
          ),
        for (final code in overview.warnings)
          if (AppStrings.managementWarning(
                code,
                overview.provisionalBudgetDeadline,
              )
              case final label?)
            SpStatusBadge(label: label, tone: SpTone.warning),
        if (overview.terms.isEmpty) const Text(AppStrings.managementTermsEmpty),
        for (final term in overview.terms.reversed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              '${term.fullName} · '
              '${term.isManager ? AppStrings.managementRoleManager : AppStrings.managementRoleAuditor}',
            ),
            subtitle: Text(
              '${term.startsOn} – ${term.endsBefore ?? 'devam ediyor'}',
            ),
          ),
        if (widget.canManage && _hasActiveHandoverOverlap(overview)) ...[
          const SizedBox(height: 8),
          testId(
            'complete_handover_button',
            OutlinedButton(
              key: const Key('complete_handover_button'),
              onPressed: _saving
                  ? null
                  : () => _save(
                      () => widget.repository.completeHandover(),
                      stepUpReason: AppStrings.managementHandoverStepUp,
                    ),
              child: const Text(AppStrings.completeHandoverButton),
            ),
          ),
        ],
        if (!widget.canManage)
          testId(
            'management_term_years_value',
            ReadOnlyFigureRow(
              label: AppStrings.managementTermLength,
              value: overview.termYears == 2
                  ? AppStrings.managementTermTwoYears
                  : AppStrings.managementTermOneYear,
            ),
          )
        else ...[
          const SizedBox(height: 16),
          Text(AppStrings.managementTermLength, style: headline),
          Wrap(
            spacing: 8,
            children: [
              for (final (years, label) in const [
                (1, AppStrings.managementTermOneYear),
                (2, AppStrings.managementTermTwoYears),
              ])
                testId(
                  'management_term_years_$years',
                  ChoiceChip(
                    key: Key('management_term_years_$years'),
                    label: Text(label),
                    selected: overview.termYears == years,
                    onSelected: _saving
                        ? null
                        : (_) => _save(
                            () => widget.repository.setTermYears(years),
                          ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Text('Genel kurul zamanı', style: headline),
        testId(
          'assembly_deadline_value',
          Text(
            overview.assemblyDeadline == null
                ? 'Son tarih belirlenmedi'
                : 'Son tarih: ${trDay('${overview.assemblyDeadline}')}',
          ),
        ),
        if (widget.canManage) ...[
          testId(
            'assembly_plan_month',
            OutlinedButton(
              key: const Key('assembly_plan_month'),
              onPressed: _saving ? null : _pickPlanMonth,
              child: Text(
                _planMonth == null ? 'Yasal varsayılan' : '${_planMonth!}. ay',
              ),
            ),
          ),
          if (_planMonth != null)
            testId(
              'assembly_plan_article',
              TextField(
                key: const Key('assembly_plan_article'),
                controller: _planArticle,
                decoration: const InputDecoration(
                  labelText: 'Yönetim planı maddesi',
                ),
              ),
            ),
          testId(
            'assembly_schedule_save',
            TextButton(
              key: const Key('assembly_schedule_save'),
              onPressed: _saving ? null : _saveSchedule,
              child: const Text('Genel kurul zamanını kaydet'),
            ),
          ),
        ],
        if (widget.canManage && _options != null) ..._electionForm(headline),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }

  List<Widget> _electionForm(TextStyle? headline) {
    final canSave =
        !_saving &&
        _decision != null &&
        (_managers.isNotEmpty || _auditors.isNotEmpty);
    return [
      const SizedBox(height: 24),
      Text(AppStrings.managementElectionTitle, style: headline),
      if (_eligibleDecisions.isEmpty)
        const Text(AppStrings.managementElectionNoDecision)
      else
        testId(
          'election_decision',
          OutlinedButton(
            key: const Key('election_decision'),
            onPressed: _pickDecision,
            child: Text(
              _decision == null
                  ? AppStrings.managementElectionDecision
                  : _decisionLabel(_decision!),
            ),
          ),
        ),
      _people(
        'election_add_manager',
        AppStrings.managementElectionAddManager,
        _managers,
      ),
      if (_managers.isNotEmpty) ...[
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
                'election_handover_days_${days ?? 0}',
                ChoiceChip(
                  key: Key('election_handover_days_${days ?? 0}'),
                  label: Text(label),
                  selected: _handoverDays == days,
                  onSelected: (_) => setState(() => _handoverDays = days),
                ),
              ),
          ],
        ),
      ],
      _people(
        'election_add_auditor',
        AppStrings.managementElectionAddAuditor,
        _auditors,
      ),
      const SizedBox(height: 12),
      testId(
        'election_save',
        FilledButton(
          key: const Key('election_save'),
          onPressed: canSave ? _record : null,
          child: const Text(AppStrings.managementElectionSave),
        ),
      ),
    ];
  }

  Widget _people(String id, String label, List<ElectionCandidate> chosen) =>
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final person in chosen)
            InputChip(
              label: Text(person.fullName),
              onDeleted: () => setState(() {
                chosen.remove(person);
                _clearIneligibleDecision();
              }),
            ),
          testId(
            id,
            TextButton.icon(
              key: Key(id),
              onPressed: () => _addPerson(chosen, label),
              icon: const Icon(Icons.person_add_alt),
              label: Text(label),
            ),
          ),
        ],
      );
}
