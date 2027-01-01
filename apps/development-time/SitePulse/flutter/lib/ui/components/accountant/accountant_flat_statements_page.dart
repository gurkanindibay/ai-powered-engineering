import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../payments/resident_statement_page.dart';
import '../app_fullscreen_page.dart';

/// Every flat's read-only statement, searchable by flat or resident name, so a
/// statement opens from any month (#2261 UX7-7).
class AccountantFlatStatementsPage extends StatefulWidget {
  const AccountantFlatStatementsPage({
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
  State<AccountantFlatStatementsPage> createState() =>
      _AccountantFlatStatementsPageState();
}

class _AccountantFlatStatementsPageState
    extends State<AccountantFlatStatementsPage> {
  late final Future<List<HomeOwnerItem>> _units = widget.repository.homeOwners(
    widget.siteId,
  );
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matches(HomeOwnerItem unit) {
    final query = foldTurkish(_query.trim());
    if (query.isEmpty) return true;
    final flat = unitLabel(unit.block, unit.unitNo);
    return [
      flat,
      unit.ownerFullName,
      unit.tenantFullName ?? '',
    ].any((value) => foldTurkish(value).contains(query));
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Daire ekstreleri',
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
          return const SpGuidanceCard(
            icon: Icons.apartment_outlined,
            title: 'Kayıtlı daire yok',
            message: 'Bu sitede henüz tanımlı daire bulunmuyor.',
            tone: SpTone.neutral,
          );
        }
        final filtered = units.where(_matches).toList(growable: false);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            testId(
              'accountant_flat_statements_search',
              TextField(
                key: const Key('accountant_flat_statements_search'),
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Daire veya sakin ara',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Aramayı temizle',
                          icon: const Icon(SpIcons.close),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (filtered.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.md),
                child: SpGuidanceCard(
                  icon: Icons.search_off,
                  title: 'Aramaya uyan daire yok',
                  message: 'Daire numarası, blok veya sakin adıyla arayın.',
                  tone: SpTone.neutral,
                ),
              )
            else
              for (final unit in filtered)
                testId(
                  'accountant_flat_statement_${unit.unitId}',
                  ListTile(
                  key: Key('accountant_flat_statement_${unit.unitId}'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    SpIcons.home,
                    color: AppColors.accentCyan,
                  ),
                  title: Text(unitLabel(unit.block, unit.unitNo)),
                  subtitle: Text(
                    [
                      if (unit.ownerFullName.trim().isNotEmpty)
                        'Malik: ${unit.ownerFullName}',
                      if ((unit.tenantFullName ?? '').trim().isNotEmpty)
                        'Kiracı: ${unit.tenantFullName}',
                    ].join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => AppFullscreenPage.push<void>(
                    context: context,
                    builder: (_) => ResidentStatementPage(
                      unitId: unit.unitId,
                      subtitle: unitLabel(unit.block, unit.unitNo),
                      repository: widget.statementRepository,
                      staffView: true,
                      readOnlyRole: true,
                    ),
                  ),
                ),
                ),
          ],
        );
      },
    ),
  );
}
