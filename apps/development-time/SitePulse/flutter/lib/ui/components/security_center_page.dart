import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';
import 'package:sitepulse_domain/domain/models/audit_export_file.dart';
import 'package:sitepulse_domain/domain/models/audit_event_filter.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/design_system/sp_error_state.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../testing/test_id.dart';
import 'app_fullscreen_page.dart';
import 'audit_event_tile.dart';
import 'audit_labels.dart';
import 'sp_dialog_pages.dart';
import 'audit_export_saver.dart';
import 'step_up_prompt.dart';

/// Date windows offered by the audit filter. The server accepts at most 92 days.
/// Keys are internal identifiers; [_auditPeriodTitles] holds the Turkish text.
const Map<String, Duration?> _auditPeriods = {
  'Any time': null,
  'Last 24 hours': Duration(hours: 24),
  'Last 7 days': Duration(days: 7),
  'Last 30 days': Duration(days: 30),
  'Last 90 days': Duration(days: 90),
};
const Map<String, String> _auditPeriodTitles = {
  'Any time': 'Tüm zamanlar',
  'Last 24 hours': 'Son 24 saat',
  'Last 7 days': 'Son 7 gün',
  'Last 30 days': 'Son 30 gün',
  'Last 90 days': 'Son 90 gün',
};
const List<String> _auditOutcomes = ['SUCCESS', 'DENIED', 'FAILURE'];
const Map<String, String> _auditOutcomeTitles = {
  'SUCCESS': 'Başarılı',
  'DENIED': 'Reddedildi',
  'FAILURE': 'Başarısız',
};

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
const Map<String, String> _auditCategoryTitles = {
  'AUTH': 'Kimlik doğrulama',
  'PAYMENT': 'Ödeme',
  'LEDGER': 'Defter',
  'BANK': 'Banka',
  'ROLE': 'Rol',
  'REGISTRATION': 'Kayıt',
  'UNIT': 'Birim',
  'SITE': 'Site',
  'SUPPORT': 'Destek',
  'ACCOUNTANT': 'Muhasebeci',
  'DUES': 'Aidat',
  'FISCAL': 'Mali yıl',
  'PERSON': 'Kişi',
  'AUDIT': 'Denetim',
};
const String _anyOption = 'Any';
const String _anyOptionTitle = 'Tümü';

/// Display text for a filter option; the option value itself stays the server code.
String _optionTitle(String option) {
  if (option == _anyOption) return _anyOptionTitle;
  return _auditPeriodTitles[option] ??
      _auditCategoryTitles[option] ??
      _auditOutcomeTitles[option] ??
      option;
}

/// Tenant-scoped audit access. Sensitive actions ask for the password on demand (see `step_up_prompt.dart`).
class SecurityCenterPage extends StatefulWidget {
  final UserSession session;
  final AuthSecurityRepository? repository;

  /// Overrides how a finished export reaches the user (tests).
  final AuditExportSaver? exportSaver;
  const SecurityCenterPage({
    super.key,
    required this.session,
    this.repository,
    this.exportSaver,
    this.initialSiteId,
    this.initialSiteName,
  });

  /// Opens the list already filtered to one site (a SaaS site card action).
  final String? initialSiteId;
  final String? initialSiteName;

  @override
  State<SecurityCenterPage> createState() => _SecurityCenterPageState();
}

class _SecurityCenterPageState extends State<SecurityCenterPage> {
  List<AuditEvent> _events = const [];
  // Independent busy flags: listing and exporting never block each other.
  bool _listLoading = false;
  bool _exporting = false;
  // Set only by a failed list load; never shown as the empty state.
  String? _listError;
  // Set only by a failed export; keeps the loaded list untouched.
  String? _exportError;
  String? _exportNotice;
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
  String? _siteId;
  // Sites seen in loaded events, so a filtered list keeps every choice.
  final Map<String, String> _sites = {};
  String? _actorId;
  String? _resourceType;
  bool _filtersExpanded = false;
  // Actors and record types seen in loaded events, for the filter pickers.
  final Map<String, String> _actors = {};
  final Map<String, String> _resourceTypes = {};
  AuditEventFilter _filter = const AuditEventFilter();

  AuthSecurityRepository get _repo =>
      widget.repository ?? RepositoryRegistry.authSecurity();

  @override
  void initState() {
    super.initState();
    if (widget.initialSiteId case final siteId? when siteId.isNotEmpty) {
      _siteId = siteId;
      _sites[siteId] = widget.initialSiteName ?? siteId;
      _filter = AuditEventFilter(siteId: siteId);
    }
    if (widget.session.hasPermission('AUDIT_LOG_READ')) {
      _load();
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

  Future<void> _applyFilters() {
    final window = _auditPeriods[_periodLabel];
    final now = DateTime.now().toUtc();
    setState(() {
      _filter = AuditEventFilter(
        from: window == null ? null : now.subtract(window),
        to: window == null ? null : now,
        actionCategory: _category,
        actor: _actorId,
        outcome: _outcome,
        resourceType: _resourceType,
        siteId: _siteId,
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
      _siteId = null;
      _actorId = null;
      _resourceType = null;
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
      labelOf: _optionTitle,
      selected: selected ?? _anyOption,
      idOf: (o) => '${idPrefix}_option_$o',
    );
    if (choice == null || !mounted) return;
    setState(() => assign(choice == _anyOption ? null : choice));
  }

  /// A picker over values seen in the loaded events, keyed by server code.
  Widget _seenPicker({
    required String id,
    required String title,
    required Map<String, String> seen,
    required String? selected,
    required void Function(String?) assign,
  }) => testId(
    id,
    OutlinedButton(
      key: Key(id),
      onPressed: _listLoading
          ? null
          : () async {
              final choice = await showSpSelection<String>(
                context: context,
                title: title,
                options: [_anyOption, ...seen.keys],
                labelOf: (o) => seen[o] ?? _optionTitle(o),
                selected: selected ?? _anyOption,
                idOf: (o) => '${id}_option_$o',
              );
              if (choice == null || !mounted) return;
              setState(() => assign(choice == _anyOption ? null : choice));
            },
      child: Text('$title: ${seen[selected] ?? _optionTitle(_anyOption)}'),
    ),
  );

  /// Two sites may share a name; only then is the id needed, on each of them.
  Map<String, String> _siteChoices() {
    final names = _sites.values.toList();
    return {
      for (final MapEntry(key: id, value: name) in _sites.entries)
        id: names.where((n) => n == name).length > 1 ? '$name (#$id)' : name,
    };
  }

  Widget _buildFilters(bool compact) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (compact)
        OutlinedButton.icon(
          onPressed: () => setState(() => _filtersExpanded = !_filtersExpanded),
          icon: const Icon(Icons.filter_list),
          label: Text(_filtersExpanded ? 'Filtreleri gizle' : 'Filtreler'),
        ),
      if (!compact || _filtersExpanded) ...[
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
                        title: 'Dönem',
                        options: _auditPeriods.keys
                            .where((k) => k != 'Any time')
                            .toList(),
                        selected: _periodLabel == 'Any time'
                            ? null
                            : _periodLabel,
                        assign: (v) => _periodLabel = v ?? 'Any time',
                        idPrefix: 'security_filter_period',
                      ),
                child: Text('Dönem: ${_optionTitle(_periodLabel)}'),
              ),
            ),
            testId(
              'security_filter_category',
              OutlinedButton(
                key: const Key('security_filter_category'),
                onPressed: _listLoading
                    ? null
                    : () => _pick(
                        title: 'İşlem kategorisi',
                        options: _auditCategories,
                        selected: _category,
                        assign: (v) => _category = v,
                        idPrefix: 'security_filter_category',
                      ),
                child: Text(
                  'Kategori: ${_optionTitle(_category ?? _anyOption)}',
                ),
              ),
            ),
            testId(
              'security_filter_outcome',
              OutlinedButton(
                key: const Key('security_filter_outcome'),
                onPressed: _listLoading
                    ? null
                    : () => _pick(
                        title: 'Sonuç',
                        options: _auditOutcomes,
                        selected: _outcome,
                        assign: (v) => _outcome = v,
                        idPrefix: 'security_filter_outcome',
                      ),
                child: Text('Sonuç: ${_optionTitle(_outcome ?? _anyOption)}'),
              ),
            ),
            if (_sites.isNotEmpty)
              _seenPicker(
                id: 'security_filter_site',
                title: 'Site',
                seen: _siteChoices(),
                selected: _siteId,
                assign: (v) => _siteId = v,
              ),
            if (_actors.isNotEmpty)
              _seenPicker(
                id: 'security_filter_actor',
                title: 'Kullanıcı',
                seen: _actors,
                selected: _actorId,
                assign: (v) => _actorId = v,
              ),
            if (_resourceTypes.isNotEmpty)
              _seenPicker(
                id: 'security_filter_resource_type',
                title: 'Kayıt türü',
                seen: _resourceTypes,
                selected: _resourceType,
                assign: (v) => _resourceType = v,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            testId(
              'security_filter_apply',
              FilledButton(
                key: const Key('security_filter_apply'),
                onPressed: _listLoading ? null : _applyFilters,
                child: const Text('Filtreleri uygula'),
              ),
            ),
            testId(
              'security_filter_clear',
              TextButton(
                key: const Key('security_filter_clear'),
                onPressed: _listLoading ? null : _clearFilters,
                child: const Text('Filtreleri temizle'),
              ),
            ),
          ],
        ),
      ],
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
        for (final row in rows) {
          if (row.siteId case final id?) {
            _sites[id] = auditSiteLabel(row)!;
          }
          if (row.actorId case final id?) _actors[id] = auditActorLabel(row);
          if (auditTableLabels[row.resourceType.toLowerCase()]
              case final label?) {
            // The same label is offered once; the server matches both spellings.
            if (!_resourceTypes.containsValue(label)) {
              _resourceTypes[row.resourceType] = label;
            }
          }
        }
        _before = rows.isEmpty ? _before : rows.last.eventId;
        _more = rows.length == 100;
      });
    } on ApiException {
      if (mounted && generation == _listGeneration) {
        setState(
          () => _listError = 'Denetim kaydına erişilemiyor veya izniniz yok.',
        );
      }
    } catch (_) {
      if (mounted && generation == _listGeneration) {
        setState(() => _listError = 'Denetim olayları yüklenemedi.');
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
      _exportNotice = null;
    });
    try {
      // The server builds the file for the active filter; when it asks for a
      // recent password check the same request is retried once after the prompt.
      final result = await runWithStepUp(
        context,
        reason:
            'Denetim kaydını dışa aktarmak için şifrenizi girmeniz gerekir.',
        repository: _repo,
        action: () async {
          final file = await _repo.exportAuditEvents(filter: _filter);
          return file == null
              ? {'success': false, 'needs_step_up': true}
              : {'success': true, 'file': file};
        },
      );
      final file = result?['file'];
      if (!mounted) {
        return;
      }
      if (file is! AuditExportFile) {
        setState(
          () => _exportError =
              'Denetim dışa aktarımı için şifre doğrulaması gerekiyor.',
        );
        return;
      }
      await (widget.exportSaver ?? saveAuditExport)(file);
      if (mounted) {
        setState(
          () => _exportNotice = 'Denetim dışa aktarımı hazır: ${file.filename}',
        );
      }
    } on ApiException {
      if (mounted) {
        setState(
          () => _exportError =
              'Denetim dışa aktarımı kullanılamıyor veya izniniz yok.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _exportError = 'Denetim olayları dışa aktarılamadı.');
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
            title: 'Denetim olayları kullanılamıyor',
            message: _listError,
            retryLabel: 'Yeniden dene',
            onRetry: _load,
          ),
        ),
      ];
    }
    if (firstLoad) {
      return const [Text('Yetki kapsamınızda olay yok.')];
    }
    return [
      for (final event in _events) AuditEventTile(event: event),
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
            child: Text(
              _listError != null ? 'Yeniden dene' : 'Daha eski olayları yükle',
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Denetim kayıtları',
    subtitle: 'Yetkili olduğunuz kapsam',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.session.hasPermission('AUDIT_LOG_READ')) ...[
          const SizedBox(height: AppSpacing.xl),
          const Text(
            'Denetim olayları',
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
                label: const Text('Denetim olaylarını dışa aktar (CSV)'),
              ),
            ),
          if (_exportNotice != null)
            testId(
              'security_export_done',
              Text(_exportNotice!, key: const Key('security_export_done')),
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
              title: const Text('Denetim erişim olaylarını göster'),
            ),
          ),
          _buildFilters(
            MediaQuery.sizeOf(context).width < AppBreakpoints.medium,
          ),
          ..._auditList(),
        ],
      ],
    ),
  );
}
