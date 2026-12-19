import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';
import 'package:sitepulse_domain/domain/models/audit_event_filter.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/design_system/sp_error_state.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../testing/test_id.dart';
import 'app_fullscreen_page.dart';
import 'sp_dialog_pages.dart';
import 'step_up_prompt.dart';

/// Date windows offered by the audit filter. The server accepts at most 92 days.
const Map<String, Duration?> _auditPeriods = {
  'Any time': null,
  'Last 24 hours': Duration(hours: 24),
  'Last 7 days': Duration(days: 7),
  'Last 30 days': Duration(days: 30),
  'Last 90 days': Duration(days: 90),
};
const List<String> _auditOutcomes = ['SUCCESS', 'DENIED', 'FAILURE'];

/// First segments of the action names the backend emits (migrations and handlers).
const List<String> _auditCategories = [
  'AUTH',
  'PAYMENT',
  'LEDGER',
  'BANK',
  'ROLE',
  'REGISTRATION',
  'UNIT',
  'SITE',
  'SUPPORT',
  'ACCOUNTANT',
  'DUES',
  'FISCAL',
  'PERSON',
  'AUDIT',
];
const String _anyOption = 'Any';

/// Session verification and tenant-scoped audit access.
class SecurityCenterPage extends StatefulWidget {
  final UserSession session;
  final AuthSecurityRepository? repository;
  const SecurityCenterPage({super.key, required this.session, this.repository});

  @override
  State<SecurityCenterPage> createState() => _SecurityCenterPageState();
}

class _SecurityCenterPageState extends State<SecurityCenterPage> {
  final _password = TextEditingController();
  List<AuditEvent> _events = const [];
  String? _message;
  String? _passwordError;
  // Independent busy flags: verifying, listing and exporting never block each other.
  bool _verifying = false;
  bool _listLoading = false;
  bool _exporting = false;
  // Set only by a failed list load; never shown as the empty state.
  String? _listError;
  // Set only by a failed export; keeps the loaded list untouched.
  String? _exportError;
  // Becomes true only after a successful full page; false until then.
  bool _more = false;
  int? _before;
  // Defensive: bumped on reset so a stale in-flight page cannot overwrite a newer
  // list. The controls are disabled while loading, so this should not trigger today.
  int _listGeneration = 0;
  bool _includeAccessEvents = false;
  // Draft values edited by the controls; `_filter` is what the list is loaded with.
  String _periodLabel = 'Any time';
  String? _outcome;
  String? _category;
  final _actor = TextEditingController();
  final _resourceType = TextEditingController();
  AuditEventFilter _filter = const AuditEventFilter();

  AuthSecurityRepository get _repo =>
      widget.repository ?? RepositoryRegistry.authSecurity();

  @override
  void initState() {
    super.initState();
    if (widget.session.hasPermission('AUDIT_LOG_READ')) {
      _load();
    }
  }

  @override
  void dispose() {
    _password.dispose();
    _actor.dispose();
    _resourceType.dispose();
    super.dispose();
  }

  static String _failureMessage(Object error) =>
      switch (classifyStepUpFailure(error)) {
        StepUpFailure.sessionExpired =>
          'Your session has expired. Please sign in again.',
        StepUpFailure.tooManyAttempts =>
          'Too many attempts. Wait a minute and try again.',
        StepUpFailure.unreachable =>
          'Unable to reach the server. Try again shortly.',
      };

  Future<void> _verify() async {
    if (_password.text.isEmpty) {
      setState(() => _passwordError = 'Enter your password.');
      return;
    }
    setState(() {
      _verifying = true;
      _passwordError = null;
      _message = null;
    });
    final password = _password.text;
    _password.clear();
    try {
      final verified = await _repo.verifyStepUpPassword(password);
      if (mounted) {
        setState(
          () => _message = verified
              ? 'Sensitive actions are verified for five minutes.'
              : 'Verification failed. Check your password and try again.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _message = _failureMessage(error));
      }
    } finally {
      if (mounted) {
        setState(() => _verifying = false);
      }
    }
  }

  Future<void> _toggleAccessEvents(bool value) {
    setState(() {
      _includeAccessEvents = value;
      _events = const [];
      _before = null;
      _more = false;
      _listError = null;
      _listGeneration++;
    });
    return _load();
  }

  static String? _textOrNull(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _applyFilters() {
    final window = _auditPeriods[_periodLabel];
    final now = DateTime.now().toUtc();
    setState(() {
      _filter = AuditEventFilter(
        from: window == null ? null : now.subtract(window),
        to: window == null ? null : now,
        actionCategory: _category,
        actor: _textOrNull(_actor),
        outcome: _outcome,
        resourceType: _textOrNull(_resourceType),
      );
      _events = const [];
      _before = null;
      _more = false;
      _listError = null;
      _listGeneration++;
    });
    return _load();
  }

  Future<void> _clearFilters() {
    setState(() {
      _periodLabel = 'Any time';
      _outcome = null;
      _category = null;
      _actor.clear();
      _resourceType.clear();
    });
    return _applyFilters();
  }

  Future<void> _pick({
    required String title,
    required List<String> options,
    required String? selected,
    required void Function(String?) assign,
    required String idPrefix,
  }) async {
    final choice = await showSpSelection<String>(
      context: context,
      title: title,
      options: [_anyOption, ...options],
      labelOf: (o) => o,
      selected: selected ?? _anyOption,
      idOf: (o) => '${idPrefix}_option_$o',
    );
    if (choice == null || !mounted) return;
    setState(() => assign(choice == _anyOption ? null : choice));
  }

  Widget _buildFilters() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: AppSpacing.sm),
      Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          testId(
            'security_filter_period',
            OutlinedButton(
              key: const Key('security_filter_period'),
              onPressed: _listLoading
                  ? null
                  : () => _pick(
                      title: 'Period',
                      options: _auditPeriods.keys
                          .where((k) => k != 'Any time')
                          .toList(),
                      selected: _periodLabel == 'Any time'
                          ? null
                          : _periodLabel,
                      assign: (v) => _periodLabel = v ?? 'Any time',
                      idPrefix: 'security_filter_period',
                    ),
              child: Text('Period: $_periodLabel'),
            ),
          ),
          testId(
            'security_filter_category',
            OutlinedButton(
              key: const Key('security_filter_category'),
              onPressed: _listLoading
                  ? null
                  : () => _pick(
                      title: 'Action category',
                      options: _auditCategories,
                      selected: _category,
                      assign: (v) => _category = v,
                      idPrefix: 'security_filter_category',
                    ),
              child: Text('Category: ${_category ?? _anyOption}'),
            ),
          ),
          testId(
            'security_filter_outcome',
            OutlinedButton(
              key: const Key('security_filter_outcome'),
              onPressed: _listLoading
                  ? null
                  : () => _pick(
                      title: 'Outcome',
                      options: _auditOutcomes,
                      selected: _outcome,
                      assign: (v) => _outcome = v,
                      idPrefix: 'security_filter_outcome',
                    ),
              child: Text('Outcome: ${_outcome ?? _anyOption}'),
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.sm),
      testId(
        'security_filter_actor',
        TextFormField(
          key: const Key('security_filter_actor'),
          controller: _actor,
          decoration: const InputDecoration(labelText: 'Actor (user ID)'),
        ),
      ),
      testId(
        'security_filter_resource_type',
        TextFormField(
          key: const Key('security_filter_resource_type'),
          controller: _resourceType,
          decoration: const InputDecoration(labelText: 'Resource type'),
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      Row(
        children: [
          testId(
            'security_filter_apply',
            FilledButton(
              key: const Key('security_filter_apply'),
              onPressed: _listLoading ? null : _applyFilters,
              child: const Text('Apply filters'),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          testId(
            'security_filter_clear',
            TextButton(
              key: const Key('security_filter_clear'),
              onPressed: _listLoading ? null : _clearFilters,
              child: const Text('Clear filters'),
            ),
          ),
        ],
      ),
    ],
  );

  Future<void> _load() async {
    final generation = _listGeneration;
    setState(() {
      _listLoading = true;
      _listError = null;
    });
    try {
      final rows = await _repo.fetchAuditEvents(
        beforeEventId: _before,
        includeAccessEvents: _includeAccessEvents,
        filter: _filter,
      );
      if (!mounted || generation != _listGeneration) {
        return;
      }
      setState(() {
        _events = [..._events, ...rows];
        _before = rows.isEmpty ? _before : rows.last.eventId;
        _more = rows.length == 100;
      });
    } on ApiException {
      if (mounted && generation == _listGeneration) {
        setState(
          () => _listError = 'Audit access is unavailable or not permitted.',
        );
      }
    } catch (_) {
      if (mounted && generation == _listGeneration) {
        setState(() => _listError = 'Unable to load audit events.');
      }
    } finally {
      if (mounted && generation == _listGeneration) {
        setState(() => _listLoading = false);
      }
    }
  }

  Future<void> _export() async {
    setState(() {
      _exporting = true;
      _exportError = null;
    });
    try {
      // Export intentionally ignores the paging cursor: it is always the newest
      // 100 events (see the 'Up to 100 recent events' subtitle).
      final rows = await _repo.fetchAuditEvents(
        export: true,
        includeAccessEvents: _includeAccessEvents,
        filter: _filter,
      );
      if (!mounted) {
        return;
      }
      await AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => AppFullscreenPage(
          title: 'Audit export',
          subtitle: 'Up to 100 recent events',
          child: SelectableText(
            const JsonEncoder.withIndent('  ')
                .convert(rows.map((e) => e.toJson()).toList()),
          ),
        ),
      );
    } on ApiException {
      if (mounted) {
        setState(
          () => _exportError = 'Audit export is unavailable or not permitted.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _exportError = 'Unable to export audit events.');
      }
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  static Widget _listLoader() => testId(
    'security_list_loading',
    const LinearProgressIndicator(key: Key('security_list_loading')),
  );

  List<Widget> _auditList() {
    final firstLoad = _events.isEmpty;
    if (firstLoad && _listLoading) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: _listLoader(),
        ),
      ];
    }
    if (firstLoad && _listError != null) {
      return [
        testId(
          'security_list_error',
          SpErrorState(
            key: const Key('security_list_error'),
            title: 'Audit events unavailable',
            message: _listError,
            retryLabel: 'Retry',
            onRetry: _load,
          ),
        ),
      ];
    }
    if (firstLoad) {
      return const [Text('No events in your scope.')];
    }
    return [
      for (final event in _events)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(event.action),
          subtitle: Text(
            '${event.occurredAtText} · ${event.actorId ?? event.actorKind}\n${event.resourceType} ${event.resourceId ?? ''}',
          ),
          trailing: Text(event.rawOutcome ?? ''),
        ),
      if (_listError != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: testId(
            'security_list_page_error',
            Text(_listError!, key: const Key('security_list_page_error')),
          ),
        ),
      if (_listLoading)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: _listLoader(),
        ),
      if (_more || _listError != null)
        testId(
          'security_more',
          OutlinedButton(
            key: const Key('security_more'),
            onPressed: _listLoading ? null : _load,
            child: Text(_listError != null ? 'Retry' : 'Load older events'),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Security and audit',
    subtitle: 'Your current authorized scope',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Verify sensitive actions',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.md),
        testId(
          'security_password',
          TextFormField(
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) {
              if (!_verifying) _verify();
            },
            key: const Key('security_password'),
            controller: _password,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Current password',
              errorText: _passwordError,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        testId(
          'security_verify',
          FilledButton(
            key: const Key('security_verify'),
            onPressed: _verifying ? null : _verify,
            child: _verifying
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: testId(
                      'security_verify_loading',
                      const CircularProgressIndicator(
                        key: Key('security_verify_loading'),
                        strokeWidth: 2,
                      ),
                    ),
                  )
                : const Text('Verify for five minutes'),
          ),
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Text(_message!),
          ),
        if (widget.session.hasPermission('AUDIT_LOG_READ')) ...[
          const SizedBox(height: AppSpacing.xl),
          const Text(
            'Audit events',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          if (widget.session.hasPermission('AUDIT_LOG_EXPORT'))
            testId(
              'security_export',
              TextButton.icon(
                key: const Key('security_export'),
                onPressed: _exporting ? null : _export,
                icon: _exporting
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: testId(
                          'security_export_loading',
                          const CircularProgressIndicator(
                            key: Key('security_export_loading'),
                            strokeWidth: 2,
                          ),
                        ),
                      )
                    : const Icon(Icons.download_outlined),
                label: const Text('Open recent events for export'),
              ),
            ),
          if (_exportError != null)
            testId(
              'security_export_error',
              Text(_exportError!, key: const Key('security_export_error')),
            ),
          testId(
            'security_show_access_events',
            SwitchListTile(
              key: const Key('security_show_access_events'),
              contentPadding: EdgeInsets.zero,
              value: _includeAccessEvents,
              onChanged: _listLoading ? null : _toggleAccessEvents,
              title: const Text('Show audit access events'),
            ),
          ),
          _buildFilters(),
          ..._auditList(),
        ],
      ],
    ),
  );
}
