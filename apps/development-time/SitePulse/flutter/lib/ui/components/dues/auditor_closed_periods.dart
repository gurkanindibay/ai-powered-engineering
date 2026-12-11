import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../app_fullscreen_page.dart';
import 'closed_period_page.dart';

/// Closed months available to the auditor for inspection and pack download.
class AuditorClosedPeriods extends StatefulWidget {
  const AuditorClosedPeriods({super.key, this.periods, this.packs});

  final AccountantRepository? periods;
  final PaymentsPhase3Repository? packs;

  @override
  State<AuditorClosedPeriods> createState() => _AuditorClosedPeriodsState();
}

class _AuditorClosedPeriodsState extends State<AuditorClosedPeriods> {
  late Future<List<DuesPeriodItem>> _periods = _load();

  Future<List<DuesPeriodItem>> _load() async {
    final periods = await (widget.periods ?? RepositoryRegistry.accountant())
        .periods('');
    return periods
        .where((period) => period.periodStatus == DuesPeriodStatus.closed)
        .toList();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<DuesPeriodItem>>(
    future: _periods,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(() => _periods = _load()),
          child: const Text('Kapalı dönemler yüklenemedi. Tekrar dene'),
        );
      }
      if (!snapshot.hasData) return const CircularProgressIndicator();
      final periods = snapshot.data!;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Kapalı dönemler',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (periods.isEmpty) const Text('Kapalı dönem bulunamadı.'),
          for (final period in periods)
            testId(
              'auditor_period_${period.id}',
              TextButton(
                key: Key('auditor_period_${period.id}'),
                onPressed: () => AppFullscreenPage.push<void>(
                  context: context,
                  builder: (_) => ClosedPeriodPage(
                    period: period,
                    repository:
                        widget.packs ?? RepositoryRegistry.paymentsPhase3(),
                  ),
                ),
                child: Text(period.periodName),
              ),
            ),
        ],
      );
    },
  );
}
