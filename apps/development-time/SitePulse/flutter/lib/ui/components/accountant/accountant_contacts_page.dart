import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../design_system/sp_feedback.dart';
import '../../design_system/sp_filter_chip.dart';
import '../../payments/resident_statement_page.dart';
import '../app_fullscreen_page.dart';
import '../collapsible_note.dart';

/// Read-only owner and resident list of one assigned site (`PERSON_READ`).
/// The server blanks phone and email where the accountant has no contact grant.
class AccountantContactsPage extends StatefulWidget {
  const AccountantContactsPage({
    super.key,
    required this.siteId,
    required this.siteName,
    required this.repository,
    this.statementRepository,
  });

  final String siteId;
  final String siteName;
  final ResidentsRepository repository;
  final PaymentsPhase2Repository? statementRepository;

  @override
  State<AccountantContactsPage> createState() => _AccountantContactsPageState();
}

class _AccountantContactsPageState extends State<AccountantContactsPage> {
  late final Future<List<HomeOwnerItem>> _units = widget.repository.homeOwners(
    widget.siteId,
  );
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  bool _onlyOpenDebt = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Decimal _openDebt(HomeOwnerItem unit) =>
      unit.operationalDuesBalance + unit.capitalDuesBalance;

  bool _matches(HomeOwnerItem unit) {
    if (_onlyOpenDebt && _openDebt(unit) <= Decimal.zero) {
      return false;
    }
    final foldedQuery = foldTurkish(_query.trim());
    if (foldedQuery.isEmpty) return true;
    final flat = unitLabel(unit.block, unit.unitNo);
    final candidates = [
      flat,
      unit.block,
      unit.unitNo.toString(),
      unit.ownerFullName,
      unit.tenantFullName ?? '',
    ];
    return candidates.any((value) => foldTurkish(value).contains(foldedQuery));
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: AppStrings.accountantContactsTitle,
    subtitle: widget.siteName,
    child: FutureBuilder<List<HomeOwnerItem>>(
      future: _units,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Text(AppStrings.userErrorMessage(snapshot.error));
        }
        final units = snapshot.data ?? const <HomeOwnerItem>[];
        if (units.isEmpty) {
          return const Text(AppStrings.accountantContactsEmpty);
        }
        final filtered = units.where(_matches).toList(growable: false);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _permissionBanner(context),
            const SizedBox(height: AppSpacing.md),
            _searchControls(
              hasOpenDebt: units.any(
                (unit) =>
                    _openDebt(unit) > Decimal.zero &&
                    (_onlyOpenDebt || _matches(unit)),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (filtered.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: SpGuidanceCard(
                  icon: Icons.search_off,
                  title: AppStrings.accountantContactsNoMatches,
                  message: AppStrings.accountantContactsNoMatchesMessage,
                  tone: SpTone.neutral,
                  action: TextButton(
                    onPressed: () {
                      _searchController.clear();
                      setState(() {
                        _query = '';
                        _onlyOpenDebt = false;
                      });
                    },
                    child: Text(
                      _onlyOpenDebt
                          ? AppStrings.showAll
                          : AppStrings.accountantContactsSearchClear,
                    ),
                  ),
                ),
              )
            else
              for (final unit in filtered) _flatCard(context, unit),
          ],
        );
      },
    ),
  );

  Widget _permissionBanner(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: SpTone.info.tint(context),
      borderRadius: BorderRadius.circular(AppRadius.control),
      border: Border.all(
        color: SpTone.info.accent(context).withValues(alpha: 0.3),
      ),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Icon(
            SpIcons.info,
            size: 18,
            color: SpTone.info.accent(context),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CollapsibleNote(
                summary:
                    'Telefon ve e-posta yalnızca iletişim izniniz olduğunda görünür.',
                details: AppStrings.accountantContactsPermissionNote,
                expandLabel: 'Daha fazla',
              ),
              const SizedBox(height: AppSpacing.xs),
              testId(
                'btn_request_contact_access',
                TextButton.icon(
                  key: const Key('btn_request_contact_access'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => _requestContactAccess(context),
                  icon: const Icon(Icons.mark_email_unread_outlined, size: 16),
                  label: const Text('İletişim erişimi talep et'),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Future<void> _requestContactAccess(BuildContext context) async {
    final reason = await AppFullscreenPage.push<String>(
      context: context,
      builder: (_) => const _ContactAccessRequestPage(),
    );
    if (reason == null || !context.mounted) return;
    try {
      await widget.repository.requestContactAccess(
        siteId: widget.siteId,
        reason: reason,
      );
      if (!context.mounted) return;
      SpToast.success(
        context,
        'İletişim erişimi talebiniz site yöneticisine iletildi.',
      );
    } catch (error) {
      if (!context.mounted) return;
      SpToast.error(context, AppStrings.userErrorMessage(error));
    }
  }

  Widget _searchControls({required bool hasOpenDebt}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      testId(
        'accountant_contacts_search',
        TextField(
          key: const Key('accountant_contacts_search'),
          controller: _searchController,
          onChanged: (value) => setState(() => _query = value),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: AppStrings.accountantContactsSearchHint,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _query.isEmpty
                ? null
                : testId(
                    'accountant_contacts_search_clear',
                    IconButton(
                      key: const Key('accountant_contacts_search_clear'),
                      tooltip: AppStrings.accountantContactsSearchClear,
                      icon: const Icon(SpIcons.close),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    ),
                  ),
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      SpFilterChip(
        id: 'accountant_contacts_open_debt_filter',
        label: AppStrings.accountantContactsOpenDebtFilter,
        selected: _onlyOpenDebt,
        tone: SpTone.danger,
        onSelected: _onlyOpenDebt || hasOpenDebt
            ? () => setState(() => _onlyOpenDebt = !_onlyOpenDebt)
            : null,
      ),
    ],
  );

  Widget _flatCard(BuildContext context, HomeOwnerItem unit) {
    final label = unitLabel(unit.block, unit.unitNo);
    final debt = _openDebt(unit);
    final tenant = unit.tenantFullName?.trim() ?? '';
    final hasOwner = unit.ownerFullName.trim().isNotEmpty;
    final hasTenant = tenant.isNotEmpty;
    Widget personRow(String name, String role, String? phone, String? email) {
      final contactLine = [
        role,
        if (phone != null && phone.isNotEmpty) phone,
        if (email != null && email.isNotEmpty) email,
      ].join(' · ');
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        dense: true,
        title: Text('$label · $name'),
        subtitle: Text(contactLine),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _openStatement(context, unit),
      );
    }

    return testId(
      'accountant_flat_${unit.unitId}',
      Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (debt > Decimal.zero)
                      SpStatusBadge(
                        label:
                            '${AppStrings.accountantContactsOpenDebtLabel}: ${formatTry(debt)}',
                        tone: SpTone.danger,
                        icon: Icons.warning_amber_rounded,
                      ),
                    Text(
                      debt > Decimal.zero
                          ? 'Dairenin borcu (malik ve kiracıya aittir)'
                          : 'Dairenin açık borcu yok',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (!hasOwner && !hasTenant)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  title: Text('$label · Kayıtlı kişi yok'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openStatement(context, unit),
                ),
              if (hasOwner)
                personRow(unit.ownerFullName, 'Malik', unit.phone, unit.email),
              if (hasTenant)
                personRow(tenant, 'Kiracı', unit.tenantPhone, unit.tenantEmail),
            ],
          ),
        ),
      ),
    );
  }

  void _openStatement(BuildContext context, HomeOwnerItem unit) {
    final label = unitLabel(unit.block, unit.unitNo);
    AppFullscreenPage.push<void>(
      context: context,
      builder: (_) => ResidentStatementPage(
        unitId: unit.unitId,
        subtitle: label,
        repository: widget.statementRepository,
        staffView: true,
        readOnlyRole: true,
      ),
    );
  }
}

class _ContactAccessRequestPage extends StatefulWidget {
  const _ContactAccessRequestPage();

  @override
  State<_ContactAccessRequestPage> createState() =>
      _ContactAccessRequestPageState();
}

class _ContactAccessRequestPageState extends State<_ContactAccessRequestPage> {
  final _reasonController = TextEditingController();
  final _formKey = GlobalKey<FormState>(); // testid-lint: ignore

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.pop(context, _reasonController.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'İletişim erişimi talep et',
    child: Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          testId(
            'contact_access_reason_field',
            TextFormField(
              key: const Key('contact_access_reason_field'),
              controller: _reasonController,
              maxLines: 4,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Gerekçe',
                helperText: 'En az 5 karakter yazın.',
              ),
              validator: (value) {
                final trimmed = value?.trim() ?? '';
                if (trimmed.length < 5) {
                  return 'Gerekçe en az 5 karakter olmalıdır.';
                }
                return null;
              },
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Vazgeç'),
              ),
              const SizedBox(width: AppSpacing.sm),
              testId(
                'btn_submit_contact_access_request',
                FilledButton(
                  key: const Key('btn_submit_contact_access_request'),
                  onPressed: _submit,
                  child: const Text('Talep gönder'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
