import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

import '../../repository_registry.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import '../components/tr_formats.dart';
import 'accountant_overdue_unit_page.dart';
import 'payment_trace_section.dart';

/// The accountant's daily desk: a summary with jump links, unmatched bank
/// lines, overdue flats and the one payment list.
/// Reminders, cases and plans stay with the site manager.
class AccountantQueuesSection extends StatefulWidget {
  const AccountantQueuesSection({
    super.key,
    required this.collections,
    this.payments,
    this.residents,
    this.siteId,
    this.today,
  });

  final PaymentsPhase3Repository collections;
  final PaymentsRepository? payments;
  final ResidentsRepository? residents;

  /// Needed to read the unit's contact from the overdue list.
  final String? siteId;

  /// Overridable clock for tests.
  final DateTime? today;

  @override
  State<AccountantQueuesSection> createState() =>
      _AccountantQueuesSectionState();
}

class _AccountantQueuesSectionState extends State<AccountantQueuesSection> {
  final _exceptionsKey = GlobalKey();
  final _overdueKey = GlobalKey();
  final _paymentsKey = GlobalKey();

  (int, Decimal)? _exceptions;
  (int, Decimal)? _overdue;
  (int, Decimal)? _today;

  PaymentsRepository get _payments =>
      widget.payments ?? RepositoryRegistry.payments();

  DateTime get _now => widget.today ?? DateTime.now();

  static (int, Decimal) _figure(Iterable<Decimal> amounts) {
    var count = 0;
    var total = Decimal.zero;
    for (final amount in amounts) {
      count++;
      total += amount;
    }
    return (count, total);
  }

  void _report(VoidCallback update) {
    if (mounted) setState(update);
  }

  void _jumpTo(GlobalKey key) {
    final target = key.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 200),
      );
    }
  }

  Widget _summaryItem(
    String id,
    String label,
    (int, Decimal)? figure,
    GlobalKey target,
  ) => testId(
    id,
    InkWell(
      key: Key(id),
      onTap: () => _jumpTo(target),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: SpMetricValue(
          label: label,
          value: figure == null
              ? '—'
              : '${figure.$1} · ${formatTry(figure.$2)}',
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.sm,
        children: [
          _summaryItem(
            'desk_summary_exceptions',
            'Banka istisnaları',
            _exceptions,
            _exceptionsKey,
          ),
          _summaryItem(
            'desk_summary_overdue',
            'Geciken daireler',
            _overdue,
            _overdueKey,
          ),
          _summaryItem(
            'desk_summary_today',
            'Bugünkü ödemeler',
            _today,
            _paymentsKey,
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.lg),
      _Queue(
        key: _exceptionsKey,
        id: 'queue_bank_exceptions',
        title: 'Banka eşleştirme istisnaları',
        empty: 'Bekleyen banka satırı yok.',
        load: () async {
          final items = await _payments.openBankLines();
          _report(
            () => _exceptions = _figure(
              items.map((item) => item.transaction.amount),
            ),
          );
          return [
            for (final item in items)
              (
                '${item.transaction.senderName ?? 'Bilinmiyor'} · '
                    '${formatTry(item.transaction.amount)}',
                '${item.matchedUnitDesc} · ${item.transaction.description}',
                null,
              ),
          ];
        },
      ),
      const SizedBox(height: AppSpacing.lg),
      _Queue(
        key: _overdueKey,
        id: 'queue_overdue_units',
        title: 'Geciken daireler',
        empty: 'Geciken daire yok.',
        note:
            'Hatırlatma, takip dosyası ve ödeme planı işlemlerini site '
            'yöneticisi yapar.',
        load: () async {
          final rows = [
            for (final row
                in (await widget.collections.collectionsWorkspace()).rows)
              if (row.overdueOutstanding.sign > 0) row,
          ]..sort(
            // The server orders by total open debt; the rows show the
            // overdue part, so order by what is shown.
            (a, b) => b.overdueOutstanding.compareTo(a.overdueOutstanding),
          );
          _report(
            () => _overdue = _figure(rows.map((row) => row.overdueOutstanding)),
          );
          return [
            for (final row in rows)
              (
                '${row.unitLabel} · ${row.residentName} · '
                    '${formatTry(row.overdueOutstanding)}',
                _followUp(row),
                _UnitTap('overdue_unit_${row.unitId}', () => _openUnit(row)),
              ),
          ];
        },
      ),
      const SizedBox(height: AppSpacing.lg),
      PaymentTraceSection(
        key: _paymentsKey,
        repository: widget.payments,
        today: _now,
        onLoaded: (entries) => _report(
          () => _today = _figure([
            for (final entry in entries)
              if (isPaidOn(entry, _now))
                entry.isReversal ? -entry.amount : entry.amount,
          ]),
        ),
      ),
    ],
  );

  Future<void> _openUnit(CollectionsDebtorRow row) =>
      AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => AccountantOverdueUnitPage(
          row: row,
          siteId: widget.siteId,
          residents: widget.residents,
        ),
      );

  static String _followUp(CollectionsDebtorRow row) => [
    '${row.oldestDaysOverdue} gün gecikme',
    row.lastReminderOn == null
        ? 'hatırlatma yok'
        : 'son hatırlatma ${trDay(row.lastReminderOn!)}',
    if (row.caseId != null) 'takip dosyası açık',
    if (row.planId != null) 'ödeme planı var',
  ].join(' · ');
}

class _UnitTap {
  const _UnitTap(this.id, this.onTap);

  final String id;
  final VoidCallback onTap;
}

class _Queue extends StatefulWidget {
  const _Queue({
    super.key,
    required this.id,
    required this.title,
    required this.empty,
    required this.load,
    this.note,
  });

  final String id;
  final String title;
  final String empty;
  final String? note;
  final Future<List<(String, String, _UnitTap?)>> Function() load;

  @override
  State<_Queue> createState() => _QueueState();
}

class _QueueState extends State<_Queue> {
  late Future<List<(String, String, _UnitTap?)>> _items = _load();

  Future<List<(String, String, _UnitTap?)>> _load() async {
    try {
      return await widget.load();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Accountant queue request failed',
        tag: 'Payments',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Widget _row(String title, String subtitle, _UnitTap? tap) {
    final tile = ListTile(
      key: tap == null ? null : Key(tap.id),
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: tap == null ? null : const Icon(Icons.chevron_right),
      onTap: tap?.onTap,
    );
    return tap == null ? tile : testId(tap.id, tile);
  }

  @override
  Widget build(BuildContext context) => testId(
    widget.id,
    FutureBuilder<List<(String, String, _UnitTap?)>>(
      future: _items,
      builder: (context, snapshot) {
        final items = snapshot.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              items == null
                  ? widget.title
                  : '${widget.title} (${items.length})',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (widget.note case final note?) Text(note),
            if (snapshot.hasError) ...[
              const Text('Liste yüklenemedi.'),
              TextButton(
                onPressed: () => setState(() {
                  _items = _load();
                }),
                child: const Text('Tekrar dene'),
              ),
            ] else if (items == null)
              const LinearProgressIndicator()
            else if (items.isEmpty)
              Text(widget.empty),
            for (final (title, subtitle, tap)
                in items ?? const <(String, String, _UnitTap?)>[])
              _row(title, subtitle, tap),
          ],
        );
      },
    ),
  );
}
