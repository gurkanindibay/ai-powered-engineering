import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse/ui/components/dues/closing_pack_download.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _Packs implements PaymentsPhase3Repository {
  int? requested;

  @override
  Future<List<PeriodSnapshot>> billingPeriodSnapshots(String periodId) async =>
      [
        for (final version in const [1, 2]) _snapshot(version),
      ];

  static PeriodSnapshot _snapshot(int version) => PeriodSnapshot.fromJson({
    'snapshot_version': version,
    'closed_by': 'Muhasebe',
    'closed_at': '2026-11-01T09:00:00Z',
    'accrued': '0',
    'collected': '0',
    'outstanding': '0',
    'corrections': '0',
  });

  @override
  Future<List<int>> closingPackPdf(String periodId, int? version) async {
    requested = version;
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // covers: SC-07-25-24
  testWidgets('the list download asks for the latest versioned pack', (
    tester,
  ) async {
    final packs = _Packs();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => downloadClosingPack(
                context,
                repository: packs,
                periodId: '1',
                periodName: '2026-10',
              ),
              child: const Text('pdf'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('pdf'));
    await tester.pumpAndSettle();

    expect(packs.requested, 2);
  });
}
