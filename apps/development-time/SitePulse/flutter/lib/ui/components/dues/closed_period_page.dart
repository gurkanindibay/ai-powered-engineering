import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../app_fullscreen_page.dart';

class ClosedPeriodController extends ChangeNotifier {
  ClosedPeriodController(this.repository, this.periodId);
  final PaymentsPhase3Repository repository;
  final String periodId;
  List<PeriodSnapshot>? snapshots;
  DuesPeriodCollection? collection;
  bool failed = false;
  bool loading = false;
  bool _disposed = false;

  Future<void> load() async {
    loading = true;
    failed = false;
    notifyListeners();
    try {
      final results = await Future.wait<Object>([
        repository.billingPeriodSnapshots(periodId),
        repository.billingPeriodCollection(periodId),
      ]);
      if (_disposed) return;
      snapshots = results[0] as List<PeriodSnapshot>;
      collection = results[1] as DuesPeriodCollection;
    } catch (error, stackTrace) {
      if (_disposed) return;
      AppLogger.warn(
        'Closed period details request failed',
        tag: 'DuesPeriods',
        error: error,
        stackTrace: stackTrace,
      );
      failed = true;
    } finally {
      if (!_disposed) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class ClosedPeriodPage extends StatefulWidget {
  const ClosedPeriodPage({
    super.key,
    required this.period,
    required this.repository,
  });
  final DuesPeriodItem period;
  final PaymentsPhase3Repository repository;

  @override
  State<ClosedPeriodPage> createState() => _ClosedPeriodPageState();
}

class _ClosedPeriodPageState extends State<ClosedPeriodPage> {
  late final ClosedPeriodController controller;

  @override
  void initState() {
    super.initState();
    controller = ClosedPeriodController(widget.repository, widget.period.id)
      ..load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Kapalı dönem',
    subtitle: widget.period.periodName,
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.loading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (controller.failed) {
          return Column(
            children: [
              const Text('Dönem bilgileri yüklenemedi.'),
              TextButton(
                onPressed: controller.load,
                child: const Text('Tekrar dene'),
              ),
            ],
          );
        }
        final snapshots = controller.snapshots ?? [];
        if (snapshots.isEmpty) return const Text('Kapanış kaydı bulunamadı.');
        final latest = snapshots.last;
        final live = controller.collection!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Kapanış kaydı · v${latest.version}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              'Kapatan: ${latest.closedBy} · ${DateFormat('dd.MM.yyyy HH:mm').format(latest.closedAt.toLocal())}',
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 32,
              runSpacing: 16,
              children: [
                _figures('Kapanışta (sabit)', [
                  'Tahakkuk: ${formatTry(latest.accrued)}',
                  'Tahsil: ${formatTry(latest.collected)}',
                  'Açık: ${formatTry(latest.outstanding)}',
                  'Düzeltme: ${formatTry(latest.corrections)}',
                ]),
                _figures('Kapanıştan sonra (güncel)', [
                  'Tahsil: ${formatTry(live.collectedAfterClose)}',
                  'Gecikme bedeli: ${formatTry(live.lateFeesAfterClose)}',
                  'Düzeltme: ${formatTry(live.correctionsAfterClose)}',
                  'Bugün açık: ${formatTry(live.currentOutstanding)}',
                ]),
              ],
            ),
            const SizedBox(height: 24),
            Text('İnceleme', style: Theme.of(context).textTheme.titleLarge),
            Text(_reviewLabel(widget.period.reviewStatus)),
            const SizedBox(height: 24),
            Text(
              'Kapanış geçmişi',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (var i = snapshots.length - 1; i >= 0; i--)
              _history(snapshots[i], i > 0 ? snapshots[i - 1] : null),
          ],
        );
      },
    ),
  );

  Widget _figures(String heading, List<String> lines) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(heading, style: Theme.of(context).textTheme.titleMedium),
      for (final line in lines) Text(line),
    ],
  );

  Widget _history(PeriodSnapshot current, PeriodSnapshot? previous) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'v${current.version} · ${current.closedBy} · ${DateFormat('dd.MM.yyyy HH:mm').format(current.closedAt.toLocal())}',
      ),
      Text(
        'Tahakkuk: ${formatTry(current.accrued)} · Tahsil: ${formatTry(current.collected)} · Açık: ${formatTry(current.outstanding)} · Düzeltme: ${formatTry(current.corrections)}',
      ),
      if (previous != null)
        Text(
          'v${previous.version} farkı: Tahakkuk ${formatTry(current.accrued - previous.accrued)} · Tahsil ${formatTry(current.collected - previous.collected)} · Açık ${formatTry(current.outstanding - previous.outstanding)} · Düzeltme ${formatTry(current.corrections - previous.corrections)}',
        ),
      const SizedBox(height: 12),
    ],
  );

  String _reviewLabel(String status) => switch (status) {
    'REVIEWED' => 'İncelendi',
    'FINDING_RAISED' => 'Bulgu bildirildi',
    'FINDING_RESOLVED' => 'Bulgu çözüldü',
    'AWAITING_REVIEW' => 'İnceleme bekliyor',
    _ => 'İnceleme durumu bilinmiyor',
  };
}
