import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';
import 'package:sitepulse_domain/domain/models/audit_event_filter.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse/repository_registry.dart';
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
  bool _busy = false;
  int? _before;
  bool _more = true;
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
      _busy = true;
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
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _toggleAccessEvents(bool value) {
    setState(() {
      _includeAccessEvents = value;
      _events = const [];
      _before = null;
      _more = true;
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
      _more = true;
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
              onPressed: _busy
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
              onPressed: _busy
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
              onPressed: _busy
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
              onPressed: _busy ? null : _applyFilters,
              child: const Text('Apply filters'),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          testId(
            'security_filter_clear',
            TextButton(
              key: const Key('security_filter_clear'),
              onPressed: _busy ? null : _clearFilters,
              child: const Text('Clear filters'),
            ),
          ),
        ],
      ),
    ],
  );

  Future<void> _load({bool export = false}) async {
    setState(() => _busy = true);
    try {
      final rows = await _repo.fetchAuditEvents(
        export: export,
        beforeEventId: _before,
        includeAccessEvents: _includeAccessEvents,
        filter: _filter,
      );
      if (!mounted) {
        return;
      }
      if (export) {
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
      } else {
        setState(() {
          _events = [..._events, ...rows];
          _before = rows.isEmpty ? _before : rows.last.eventId;
          _more = rows.length == 100;
        });
      }
    } on ApiException {
      if (mounted) {
        setState(
          () => _message = 'Audit access is unavailable or not permitted.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Unable to load audit events.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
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
              if (!_busy) _verify();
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
            onPressed: _busy ? null : _verify,
            child: const Text('Verify for five minutes'),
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
                onPressed: _busy ? null : () => _load(export: true),
                icon: const Icon(Icons.download_outlined),
                label: const Text('Open recent events for export'),
              ),
            ),
          testId(
            'security_show_access_events',
            SwitchListTile(
              key: const Key('security_show_access_events'),
              contentPadding: EdgeInsets.zero,
              value: _includeAccessEvents,
              onChanged: _busy ? null : _toggleAccessEvents,
              title: const Text('Show audit access events'),
            ),
          ),
          _buildFilters(),
          for (final event in _events)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(event.action),
              subtitle: Text(
                '${event.occurredAtText} · ${event.actorId ?? event.actorKind}\n${event.resourceType} ${event.resourceId ?? ''}',
              ),
              trailing: Text(event.rawOutcome ?? ''),
            ),
          if (!_busy && _events.isEmpty) const Text('No events in your scope.'),
          if (_more)
            testId(
              'security_more',
              OutlinedButton(
                key: const Key('security_more'),
                onPressed: _busy ? null : _load,
                child: const Text('Load older events'),
              ),
            ),
        ],
        if (_busy) const LinearProgressIndicator(),
      ],
    ),
  );
}
