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
import '../../design_system/sp_filter_chip.dart';
import '../../payments/resident_statement_page.dart';
import '../app_fullscreen_page.dart';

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
              for (final unit in filtered) ...[
                _person(
                  unit,
                  unit.ownerFullName,
                  'Malik',
                  unit.phone,
                  unit.email,
                  openDebt: _openDebt(unit),
                ),
                if (unit.tenantFullName case final tenant?)
                  _person(
                    unit,
                    tenant,
                    'Kiracı',
                    unit.tenantPhone,
                    unit.tenantEmail,
                  ),
              ],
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
          child: Text(
            AppStrings.accountantContactsPermissionNote,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: SpTone.info.foreground(context)),
          ),
        ),
      ],
    ),
  );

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

  Widget _person(
    HomeOwnerItem unit,
    String name,
    String role,
    String? phone,
    String? email, {
    Decimal? openDebt,
  }) {
    final label = unitLabel(unit.block, unit.unitNo);
    final hasOpenDebt = openDebt != null && openDebt > Decimal.zero;
    final contactLine = name.isEmpty
        ? null
        : [
            role,
            if (phone != null && phone.isNotEmpty) phone,
            if (email != null && email.isNotEmpty) email,
          ].join(' · ');
    final subtitle = (contactLine == null && !hasOpenDebt)
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (contactLine != null) Text(contactLine),
              if (hasOpenDebt) ...[
                if (contactLine != null) const SizedBox(height: AppSpacing.xs),
                SpStatusBadge(
                  label:
                      '${AppStrings.accountantContactsOpenDebtLabel}: ${formatTry(openDebt)}',
                  tone: SpTone.danger,
                  icon: Icons.warning_amber_rounded,
                ),
              ],
            ],
          );

    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('$label · ${name.isEmpty ? 'Kayıtlı kişi yok' : name}'),
      // An empty flat has nobody to give a role to.
      subtitle: subtitle,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => ResidentStatementPage(
          unitId: unit.unitId,
          subtitle: label,
          repository: widget.statementRepository,
          staffView: true,
          readOnlyRole: true,
        ),
      ),
    );
  }
}
