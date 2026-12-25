import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

import '../../repository_registry.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';

/// Read-only view of one overdue flat for the accountant: its debts by month
/// and the contacts the accountant may see.
class AccountantOverdueUnitPage extends StatefulWidget {
  const AccountantOverdueUnitPage({
    super.key,
    required this.row,
    this.siteId,
    this.residents,
  });

  final CollectionsDebtorRow row;
  final String? siteId;
  final ResidentsRepository? residents;

  @override
  State<AccountantOverdueUnitPage> createState() =>
      _AccountantOverdueUnitPageState();
}

class _AccountantOverdueUnitPageState
    extends State<AccountantOverdueUnitPage> {
  late final Future<HomeOwnerItem?> _contact = _loadContact();

  Future<HomeOwnerItem?> _loadContact() async {
    final siteId = widget.siteId;
    if (siteId == null) return null;
    try {
      final units = await (widget.residents ?? RepositoryRegistry.residents())
          .homeOwners(siteId);
      return units.where((u) => u.unitId == widget.row.unitId).firstOrNull;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Overdue unit contact request failed',
        tag: 'Payments',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  static String _person(String role, String name, String? phone, String? mail) {
    final contact = [
      if (phone != null && phone.isNotEmpty) phone,
      if (mail != null && mail.isNotEmpty) mail,
    ];
    return '$role: $name · '
        '${contact.isEmpty ? 'iletişim bilgisi görünmüyor' : contact.join(' · ')}';
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final heading = Theme.of(context).textTheme.titleMedium;
    return AppFullscreenPage(
      title: row.unitLabel,
      subtitle: row.residentName,
      child: testId(
        'overdue_unit_detail',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.lg,
              runSpacing: AppSpacing.sm,
              children: [
                SpMetricValue(
                  label: 'Geciken',
                  value: formatTry(row.overdueOutstanding),
                ),
                SpMetricValue(
                  label: 'Anapara',
                  value: formatTry(row.principalOutstanding),
                ),
                SpMetricValue(
                  label: 'Gecikme tazminatı',
                  value: formatTry(row.accruedPenalty),
                ),
                SpMetricValue(
                  label: 'Toplam borç',
                  value: formatTry(row.totalOutstanding),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Borçlu aylar', style: heading),
            for (final period in row.periods)
              Text('${period.period} · ${formatTry(period.outstanding)}'),
            const SizedBox(height: AppSpacing.lg),
            Text('İletişim', style: heading),
            FutureBuilder<HomeOwnerItem?>(
              future: _contact,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                final unit = snapshot.data;
                if (unit == null) {
                  return const Text('İletişim bilgisi alınamadı.');
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _person(
                        'Malik',
                        unit.ownerFullName,
                        unit.phone,
                        unit.email,
                      ),
                    ),
                    if (unit.tenantFullName case final tenant?)
                      Text(
                        _person(
                          'Kiracı',
                          tenant,
                          unit.tenantPhone,
                          unit.tenantEmail,
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
