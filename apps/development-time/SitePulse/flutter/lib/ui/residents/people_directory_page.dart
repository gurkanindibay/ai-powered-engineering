import 'package:decimal/decimal.dart';

import '../payments/unit_balances.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/platform_env.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import '../components/sp_dialog_pages.dart';
import '../components/step_up_prompt.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse/ui/design_system/sp_filter_chip.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'person_import_page.dart';
import 'person_profile_page.dart';
import 'sp_directory_scaffold.dart';
import 'sp_person_form.dart';

/// The site's people (person module U3/U4/U8/F8): search, role and activation
/// filters, paging, the person profile and an audited CSV export.
/// One flat a listed person holds.
typedef PersonFlat = ({String unitId, String label, String relation});

class PeopleDirectoryPage extends StatefulWidget {
  final PersonDirectoryGateway? _api;
  final PersonRepository? _personRepository;
  final bool embedded;
  final bool canManagePersons;
  final ValueListenable<int>? reloadTrigger;
  final int? highlightedPersonId;

  PersonDirectoryGateway get api => _api ?? RepositoryRegistry.personDirectory();
  PersonRepository get personRepository =>
      _personRepository ?? RepositoryRegistry.person();

  /// Cross-navigation hooks, forwarded to the person card (see [PersonProfilePage]).
  final Future<void> Function(String unitId)? onOpenUnit;
  final Future<void> Function(PersonSummary person, String role)? onGiveRole;
  final Future<void> Function(PersonSummary person)? onAssignUnit;
  final Future<void> Function(PersonSummary person)? onChanged;
  final ValueChanged<PersonSummary>? onPersonCreated;

  /// Called after an import saved rows: it can add flats and residents, so the
  /// owner of the flats list has to reload it.
  final VoidCallback? onImported;

  /// The flats a person holds now, as `(unitId, label, relation)`.
  final List<PersonFlat> Function(int personId)? flatsOf;

  /// Loads open debt per unit, shown next to each flat.
  final Future<UnitBalances?> Function()? loadBalances;

  const PeopleDirectoryPage({
    super.key,
    PersonDirectoryGateway? api,
    PersonRepository? personRepository,
    this.embedded = false,
    this.canManagePersons = true,
    this.reloadTrigger,
    this.highlightedPersonId,
    this.onOpenUnit,
    this.onGiveRole,
    this.onAssignUnit,
    this.onChanged,
    this.onPersonCreated,
    this.onImported,
    this.flatsOf,
    this.loadBalances,
  }) : _api = api,
       _personRepository = personRepository;

  @override
  State<PeopleDirectoryPage> createState() => _PeopleDirectoryPageState();
}

/// Opens the standalone create-person form and offers a next step (assign unit
/// or give role) after saving so half-finished records are never left silent.
Future<PersonSummary?> openCreatePersonFlow(
  BuildContext context, {
  required PersonRepository personRepository,
  Future<void> Function(PersonSummary person)? onAssignUnit,
  Future<void> Function(PersonSummary person, String role)? onGiveRole,
}) async {
  final created = await AppFullscreenPage.push<PersonSummary>(
    context: context,
    builder: (_) => SpPersonForm(repository: personRepository),
  );
  if (created == null || !context.mounted) return null;
  SpToast.success(context, '${created.fullName} kaydedildi.');
  if (onAssignUnit != null || onGiveRole != null) {
    await AppFullscreenPage.push<void>(
      context: context,
      builder: (stepCtx) => AppFullscreenPage(
        title: 'Sonraki Adım',
        subtitle: created.fullName,
        icon: Icon(Icons.check_circle_outline, color: SpTone.success.accent(stepCtx)),
        maxWidth: 640,
        bottomBar: AppFullscreenPage.buildBottomBar(
          context: stepCtx,
          children: [
            testId(
              'person_next_dismiss_btn',
              OutlinedButton(
                key: const Key('person_next_dismiss_btn'),
                onPressed: () => Navigator.pop(stepCtx),
                child: const Text('Şimdilik geç'),
              ),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SpGuidanceCard(
              icon: Icons.person_add_alt_1_outlined,
              tone: SpTone.success,
              title: '${created.fullName} kişi dizinine eklendi',
              message: 'Bu kişiyi şimdi bir daireye atayabilir veya rol verebilirsiniz.',
            ),
            const SizedBox(height: AppSpacing.lg),
            if (onAssignUnit != null) ...[
              testId(
                'person_next_assign_unit_btn',
                FilledButton.icon(
                  key: const Key('person_next_assign_unit_btn'),
                  onPressed: () async {
                    Navigator.pop(stepCtx);
                    await onAssignUnit(created);
                  },
                  icon: const Icon(Icons.home_work_outlined),
                  label: const Text('Daireye ata'),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (onGiveRole != null)
              testId(
                'person_next_give_role_btn',
                OutlinedButton.icon(
                  key: const Key('person_next_give_role_btn'),
                  onPressed: () async {
                    final role = await showSpSelection<String>(
                      context: stepCtx,
                      title: 'Rol Seçin',
                      options: const ['HOME_OWNER', 'HOME_RESIDENT'],
                      labelOf: (r) => r == 'HOME_OWNER' ? 'Kat Maliki' : 'Sakin / Kiracı',
                      idOf: (r) => 'person_next_role_$r',
                    );
                    if (role == null || !stepCtx.mounted) return;
                    Navigator.pop(stepCtx);
                    await onGiveRole(created, role);
                  },
                  icon: const Icon(Icons.badge_outlined),
                  label: const Text('Rol ver'),
                ),
              ),
          ],
        ),
      ),
    );
  }
  return created;
}

class _PeopleDirectoryPageState extends State<PeopleDirectoryPage>
    with RestorationMixin {
  UnitBalances? _balances;

  Future<void> _loadBalances() async {
    final balances = await widget.loadBalances?.call();
    if (mounted && balances != null) setState(() => _balances = balances);
  }

  String _flatLine(int personId) {
    final flats = widget.flatsOf?.call(personId) ?? const <PersonFlat>[];
    final shown = <String>{};
    final parts = <String>[];
    for (final flat in flats) {
      shown.add(flat.unitId);
      final owed = _balances?.forPerson(flat.unitId, personId, flat.relation);
      parts.add(
        owed == null || owed <= Decimal.zero
            ? flat.label
            : '${flat.label} · Borç ${formatTry(owed)}',
      );
    }
    for (final debt
        in _balances?.outstandingUnitsForPerson(personId) ?? const []) {
      if (!shown.add(debt.unitId)) continue;
      final capacity = _debtCapacity(debt.debtorTypes);
      final suffix = capacity.isEmpty ? '' : ' ($capacity)';
      parts.add('${debt.label}$suffix · Borç ${formatTry(debt.owed)}');
    }
    return parts.join(', ');
  }

  String _debtCapacity(List<String> debtorTypes) {
    final labels = <String>[];
    for (final type in debtorTypes) {
      final label = switch (type) {
        'OWNER' => 'eski malik',
        'TENANT' => 'eski kiracı',
        _ => null,
      };
      if (label != null && !labels.contains(label)) labels.add(label);
    }
    return labels.join(' / ');
  }

  final RestorableTextEditingController _search =
      RestorableTextEditingController();
  final RestorableStringN _role = RestorableStringN(null);
  final RestorableStringN _login = RestorableStringN(null);
  final RestorableInt _page = RestorableInt(0);
  final RestorableInt _pageSize = RestorableInt(25);
  Timer? _debounce;
  final List<PersonSummary> _items = [];
  int _total = 0;
  bool _loading = false;
  bool _exporting = false;
  String? _error;
  int _requestId = 0;

  @override
  String? get restorationId => 'people_directory';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_search, 'query');
    registerForRestoration(_role, 'role');
    registerForRestoration(_login, 'login');
    registerForRestoration(_page, 'page');
    registerForRestoration(_pageSize, 'pageSize');
    _loadPage(_page.value, _pageSize.value);
  }

  @override
  void initState() {
    super.initState();
    _loadBalances();
    widget.reloadTrigger?.addListener(_onExternalReload);
  }

  @override
  void didUpdateWidget(covariant PeopleDirectoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadTrigger != widget.reloadTrigger) {
      oldWidget.reloadTrigger?.removeListener(_onExternalReload);
      widget.reloadTrigger?.addListener(_onExternalReload);
    }
  }

  void _onExternalReload() {
    if (mounted) _reload(resetPage: false, preserveItems: true);
  }

  @override
  void dispose() {
    widget.reloadTrigger?.removeListener(_onExternalReload);
    _debounce?.cancel();
    _search.dispose();
    _role.dispose();
    _login.dispose();
    _page.dispose();
    _pageSize.dispose();
    super.dispose();
  }

  Future<void> _loadPage(
    int pageIndex,
    int pageSize, {
    bool preserveItems = false,
  }) async {
    final requestId = ++_requestId;
    _page.value = pageIndex;
    _pageSize.value = pageSize;
    setState(() {
      if (!preserveItems) {
        _items.clear();
        _total = 0;
      }
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.api.directory(
        query: _search.value.text,
        role: _role.value,
        login: _login.value,
        page: pageIndex + 1,
        pageSize: pageSize,
      );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _total = page.total;
      });
    } on ApiException catch (e) {
      if (mounted && requestId == _requestId) {
        setState(() => _error = AppStrings.userErrorMessage(e));
      }
    } catch (_) {
      if (mounted && requestId == _requestId) {
        setState(() => _error = 'Sunucuya ulaşılamadı. Tekrar deneyin.');
      }
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() => _loading = false);
      }
    }
  }

  void _reload({bool resetPage = true, bool preserveItems = false}) =>
      _loadPage(
        resetPage ? 0 : _page.value,
        _pageSize.value,
        preserveItems: preserveItems,
      );

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _reload);
  }

  void _setRole(String? role) {
    setState(() => _role.value = _role.value == role ? null : role);
    _reload();
  }

  void _setLogin(String? login) {
    setState(() => _login.value = _login.value == login ? null : login);
    _reload();
  }

  Future<void> _export() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    try {
      List<int> bytes;
      try {
        bytes = await widget.api.exportCsv(
          query: _search.value.text,
          role: _role.value,
          login: _login.value,
        );
      } on ApiException catch (e) {
        if (e.code != 'STEP_UP_REQUIRED' || !mounted) rethrow;
        final verified = await showStepUpPrompt(
          context,
          reason: 'Sakin listesi kişisel veri içerir. Dışa aktarmak için şifrenizi doğrulayın; işlem denetim kaydına yazılır.',
        );
        if (!verified) return;
        bytes = await widget.api.exportCsv(
          query: _search.value.text,
          role: _role.value,
          login: _login.value,
        );
      }
      final saved = downloadBytes('sakinler.csv', bytes, 'text/csv');
      messenger.showSnackBar(
        spSnackBar(
          kind: saved ? ToastKind.success : ToastKind.warning,
          content: Text(
            saved
                ? 'Sakin listesi indirildi.'
                : 'Bu cihazda dosya indirme desteklenmiyor.',
          ),
        ),
      );
    } on ApiException catch (e) {
      messenger.showSnackBar(
        spSnackBar(kind: ToastKind.error, content: Text(AppStrings.userErrorMessage(e))),
      );
    } catch (_) {
      messenger.showSnackBar(
        spSnackBar(
          kind: ToastKind.error,
          content: const Text('Dışa aktarma yapılamadı.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _openProfile(PersonSummary person) async {
    await AppFullscreenPage.push<void>(
      context: context,
      builder: (_) => PersonProfilePage(
        loadBalances: widget.loadBalances,
        personId: person.personId,
        api: widget.api,
        onOpenUnit: widget.onOpenUnit,
        onGiveRole: widget.onGiveRole,
        onChanged: widget.onChanged,
        canManageLogin: widget.canManagePersons,
      ),
    );
    if (mounted) _reload(resetPage: false, preserveItems: true);
  }

  Future<void> _openImport() async {
    final imported = await AppFullscreenPage.push<bool>(
      context: context,
      builder: (_) => PersonImportPage(api: widget.api),
    );
    if (imported == true && mounted) {
      widget.onImported?.call();
      _reload();
    }
  }

  Future<void> _openCreatePerson() async {
    final created = await openCreatePersonFlow(
      context,
      personRepository: widget.personRepository,
      onAssignUnit: widget.onAssignUnit,
      onGiveRole: widget.onGiveRole,
    );
    if (created != null && mounted) {
      widget.onPersonCreated?.call(created);
      _reload(resetPage: false, preserveItems: true);
    }
  }

  bool get _hasNoResidentsOrOwners {
    if (_items.isEmpty) return true;
    return _items.every((p) =>
        p.ownedUnits == 0 &&
        p.occupiedUnits == 0 &&
        p.role != 'HOME_OWNER' &&
        p.role != 'HOME_RESIDENT');
  }

  @override
  Widget build(BuildContext context) {
    final actionButtons = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        if (!widget.embedded)
          testId(
            'add_person_btn',
            FilledButton.icon(
              key: const Key('add_person_btn'),
              onPressed: _openCreatePerson,
              icon: const Icon(SpIcons.personAdd, size: 16),
              label: const Text('Yeni Kişi Ekle'),
            ),
          ),
        testId(
          'people_import_btn',
          OutlinedButton.icon(
            key: const Key('people_import_btn'),
            onPressed: _openImport,
            icon: const Icon(Icons.upload_file_outlined, size: 16),
            label: const Text('İçe aktar'),
          ),
          label: 'Kişileri CSV dosyasından içe aktar',
        ),
        testId(
          'people_export_btn',
          OutlinedButton.icon(
            key: const Key('people_export_btn'),
            onPressed: _exporting ? null : _export,
            icon: const Icon(Icons.download_outlined, size: 16),
            label: const Text('CSV'),
          ),
          label: 'Kişi listesini dışa aktar',
        ),
      ],
    );

    // A phone app bar has no room for the actions beside the title.
    // There the whole page scrolls, as the taller header leaves no room below.
    final narrowPage =
        MediaQuery.sizeOf(context).width < AppBreakpoints.compactList;
    final actionsInHeader = widget.embedded || narrowPage;

    final scaffold = SpDirectoryScaffold<PersonSummary>(
      restorationId: 'people_directory_paging',
      resultKey: '${_search.value.text}|${_role.value}|${_login.value}',
      items: _items,
      totalItems: _total,
      pageIndex: _page.value,
      pageSize: _pageSize.value,
      loading: _loading,
      shrinkWrap: actionsInHeader,
      onPageChanged: _loadPage,
      resultLabel: 'kişi',
      emptyState: _error == null
          ? (_search.value.text.isNotEmpty || _role.value != null || _login.value != null
              ? testId(
                  'people_search_empty_state',
                  SpGuidanceCard(
                    key: const Key('people_search_empty_state'),
                    icon: Icons.person_search_outlined,
                    title: 'Kişi bulunamadı',
                    message: 'Aramayı veya filtreleri değiştirin.',
                    action: testId(
                      'people_directory_reset_btn',
                      TextButton(
                        key: const Key('people_directory_reset_btn'),
                        onPressed: () {
                          _search.value.clear();
                          _role.value = null;
                          _login.value = null;
                          _reload();
                        },
                        child: const Text('Filtreleri sıfırla'),
                      ),
                    ),
                  ),
                  label: 'Kişi bulunamadı',
                )
              : testId(
                  'people_empty_state',
                  SpGuidanceCard(
                    key: const Key('people_empty_state'),
                    icon: Icons.people_outline,
                    title: 'Henüz kayıtlı kişi bulunmuyor',
                    message: 'Yeni kişi ekleyebilir veya kişileri CSV dosyasından içe aktarabilirsiniz.',
                    action: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      alignment: WrapAlignment.center,
                      children: [
                        testId(
                          'people_empty_add_btn',
                          FilledButton.icon(
                            key: const Key('people_empty_add_btn'),
                            onPressed: _openCreatePerson,
                            icon: const Icon(SpIcons.personAdd, size: 16),
                            label: const Text('Yeni Kişi Ekle'),
                          ),
                        ),
                        testId(
                          'people_empty_import_btn',
                          OutlinedButton.icon(
                            key: const Key('people_empty_import_btn'),
                            onPressed: _openImport,
                            icon: const Icon(Icons.upload_file_outlined, size: 16),
                            label: const Text('Kişileri İçe Aktar'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  label: 'Henüz kayıtlı kişi bulunmuyor',
                ))
          : SpGuidanceCard(
              icon: Icons.cloud_off_outlined,
              title: 'Liste yüklenemedi',
              message: _error!,
              tone: SpTone.danger,
            ),
      itemBuilder: (context, person, _) => _PersonRow(
        flatLine: _flatLine(person.personId),
        person: person,
        highlighted: widget.highlightedPersonId == person.personId,
        onTap: () => _openProfile(person),
      ),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (actionsInHeader) ...[
            Align(alignment: Alignment.centerRight, child: actionButtons),
            const SizedBox(height: AppSpacing.sm),
          ],
          testId(
            'people_search_input',
            TextFormField(
              textInputAction: TextInputAction.search,
              key: const Key('people_search_input'),
              controller: _search.value,
              onChanged: _onSearchChanged,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Kişi ara: ad, telefon, e-posta',
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              SpFilterChip(
                id: 'people_filter_owner',
                label: 'Malikler',
                selected: _role.value == 'HOME_OWNER',
                onSelected: () => _setRole('HOME_OWNER'),
              ),
              SpFilterChip(
                id: 'people_filter_resident',
                label: 'Sakinler',
                selected: _role.value == 'HOME_RESIDENT',
                onSelected: () => _setRole('HOME_RESIDENT'),
              ),
              SpFilterChip(
                id: 'people_filter_pending',
                label: 'Etkinleştirme bekleyen',
                selected: _login.value == 'PENDING',
                tone: SpTone.warning,
                onSelected: () => _setLogin('PENDING'),
              ),
              SpFilterChip(
                id: 'people_filter_no_login',
                label: 'Giriş hesabı yok',
                selected: _login.value == 'NONE',
                onSelected: () => _setLogin('NONE'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          if (_error != null)
            SpGuidanceCard(
              icon: Icons.cloud_off_outlined,
              title: 'Liste yüklenemedi',
              message: _error!,
              tone: SpTone.danger,
            ),
          if (_hasNoResidentsOrOwners &&
              _search.value.text.isEmpty &&
              _role.value == null &&
              _login.value == null &&
              _error == null &&
              !_loading &&
              _items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: testId(
                'people_guidance_card',
                SpGuidanceCard(
                  key: const Key('people_guidance_card'),
                  icon: Icons.people_outline,
                  title: 'Henüz kayıtlı kat maliki veya sakin bulunmuyor',
                  message: 'Bu sitede henüz kayıtlı kat maliki veya sakin bulunmuyor. Kişileri CSV dosyasından içe aktararak başlayabilirsiniz.',
                  action: testId(
                    'people_guidance_import_btn',
                    ElevatedButton.icon(
                      key: const Key('people_guidance_import_btn'),
                      onPressed: _openImport,
                      icon: const Icon(Icons.upload_file_outlined, size: 16),
                      label: const Text('Kişileri İçe Aktar'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryFill,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ),
                label: 'Henüz kayıtlı kat maliki veya sakin bulunmuyor',
              ),
            ),
        ],
      ),
    );

    if (widget.embedded) {
      return scaffold;
    }

    return AppFullscreenPage(
      title: 'Kişiler',
      subtitle: _loading && _items.isEmpty ? 'Yükleniyor…' : '$_total kişi',
      icon: const Icon(Icons.badge_outlined),
      isScrollable: narrowPage,
      actions: [if (!actionsInHeader) actionButtons],
      child: scaffold,
    );
  }
}

class _PersonRow extends StatelessWidget {
  final PersonSummary person;
  final bool highlighted;
  final VoidCallback onTap;

  /// Flat labels with their open debt, e.g. `A Blok D:5 · Borç ₺10,00`.
  final String flatLine;

  const _PersonRow({
    required this.person,
    this.flatLine = '',
    this.highlighted = false,
    required this.onTap,
  });

  bool get _hasNoUnitOrRole =>
      person.ownedUnits == 0 &&
      person.occupiedUnits == 0 &&
      // Staff roles need no flat.
      !const {
        'HOME_OWNER',
        'HOME_RESIDENT',
        'SITE_MANAGER',
        'ACCOUNTANT',
        'AUDITOR',
        'SAAS_ADMIN',
      }.contains(person.role);

  @override
  Widget build(BuildContext context) {
    final loginTone = switch (person.login) {
      PersonLogin.active => SpTone.success,
      PersonLogin.pending => SpTone.warning,
      PersonLogin.none => SpTone.neutral,
    };
    final badges = Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_hasNoUnitOrRole)
          testId(
            'person_unassigned_badge_${person.personId}',
            const SpStatusBadge(
              label: 'Daire / rol yok',
              tone: SpTone.warning,
              icon: Icons.warning_amber_rounded,
            ),
          ),
        SpStatusBadge(
          label: personRoleLabel(person.role),
          tone: SpTone.info,
        ),
        SpStatusBadge(label: person.login.label, tone: loginTone),
      ],
    );
    final contact = [
      flatLine,
      person.email,
      person.phone,
    ].where((v) => v.isNotEmpty);
    return testId(
      'people_row_${person.personId}',
      Container(
        decoration: highlighted
            ? BoxDecoration(
                color: SpTone.info.tint(context),
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: SpTone.info.accent(context)),
              )
            : null,
        child: LayoutBuilder(builder: (context, constraints) {
          final narrow = constraints.maxWidth < AppBreakpoints.compactList;
          return ListTile(
            key: Key('people_row_${person.personId}'),
            contentPadding: highlighted
                ? const EdgeInsets.symmetric(horizontal: AppSpacing.sm)
                : EdgeInsets.zero,
            minVerticalPadding: AppSpacing.sm,
            onTap: onTap,
            title: Text(person.fullName),
            // On phones the badges get their own line under the contact lines.
            subtitle: narrow
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final line in contact)
                        Text(line, maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: AppSpacing.xs),
                      badges,
                    ],
                  )
                : Text(contact.join(' • ')),
            trailing: narrow ? null : badges,
          );
        }),
      ),
      label: person.fullName,
    );
  }
}
