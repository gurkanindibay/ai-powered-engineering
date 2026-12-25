import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';

import '../../../testing/test_id.dart';
import '../../payments/resident_statement_page.dart';

import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

import '../../../l10n/app_strings.dart';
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

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Malikler ve sakinler',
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
        if (units.isEmpty) return const Text('Kayıtlı daire yok.');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Telefon ve e-posta yalnızca iletişim izniniz olduğunda görünür. '
              'Hesap hareketleri için daireye dokunun.',
            ),
            for (final unit in units) ...[
              _person(
                unit,
                unit.ownerFullName,
                'Malik',
                unit.phone,
                unit.email,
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

  Widget _person(
    HomeOwnerItem unit,
    String name,
    String role,
    String? phone,
    String? email,
  ) => testId(
    'accountant_flat_${unit.unitId}_$role',
    ListTile(
      key: Key('accountant_flat_${unit.unitId}_$role'),
      contentPadding: EdgeInsets.zero,
      trailing: const Icon(Icons.receipt_long_outlined),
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
      title: Text(
        '${unitLabel(unit.block, unit.unitNo)} · ${name.isEmpty ? 'Kayıtlı kişi yok' : name}',
      ),
      // An empty flat has nobody to give a role to.
      subtitle: name.isEmpty
          ? null
          : Text(
              [
                role,
                if (phone != null && phone.isNotEmpty) phone,
                if (email != null && email.isNotEmpty) email,
              ].join(' · '),
            ),
    ),
  );
}
