import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/accountant_models.dart';

import '../../../testing/test_id.dart';
import '../dues/month_check_labels.dart';

/// Width from which the sites are compared column by column.
const double _tableWidth = 900;

typedef AccountantBoardAction = void Function(AccountantBoardRow row);

String accountantChecklistLabel(AccountantBoardRow row) =>
    switch (row.checklistStatus) {
      AccountantChecklistStatus.blocked =>
        '${row.periodName} · ${row.blockedChecks.length} kontrol engelliyor',
      AccountantChecklistStatus.ready =>
        row.warningCount == 0
            ? '${row.periodName} · kapatılabilir'
            : '${row.periodName} · kapatılabilir, ${row.warningCount} uyarı',
      AccountantChecklistStatus.inProgress => '${row.periodName} · ay sürüyor',
      AccountantChecklistStatus.upToDate => 'Açık ay yok',
    };

String _day(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}.'
    '${date.month.toString().padLeft(2, '0')}.${date.year}';

/// What the overdue days count from: the close deadline of the named month.
String _overdueLabel(AccountantBoardRow row) {
  final deadline = row.closeDueDate;
  return '${row.periodName} kapanışı ${row.daysOverdue} gün gecikti'
      '${deadline == null ? '' : ' (son gün ${_day(deadline)})'}';
}

/// The automatic close did not happen: say which checks are unmet.
String _missedAutoCloseLabel(AccountantBoardRow row) => [
  'Otomatik kapanış tamamlanmadı',
  if (row.blockedChecks.isNotEmpty)
    row.blockedChecks.map((id) => monthCheckWording(id).$2).join(' '),
].join(': ');

/// Totals over all assigned sites, whatever filter is selected.
class AccountantBoardSummary extends StatelessWidget {
  const AccountantBoardSummary({super.key, required this.rows});

  final List<AccountantBoardRow> rows;

  @override
  Widget build(BuildContext context) {
    final outstanding = rows.fold(
      Decimal.zero,
      (sum, row) => sum + row.outstanding,
    );
    final months = rows.fold(0, (sum, row) => sum + row.monthsAwaitingClose);
    final blocked = rows
        .where(
          (row) => row.checklistStatus == AccountantChecklistStatus.blocked,
        )
        .length;
    final byMonth = <String, Decimal>{};
    for (final row in rows) {
      for (final entry in row.openByMonth.entries) {
        byMonth[entry.key] = (byMonth[entry.key] ?? Decimal.zero) + entry.value;
      }
    }
    Widget figure(String id, String label, String value, SpTone tone) => testId(
      'accountant_total_$id',
      SpMetricValue(label: label, value: value, tone: tone, large: true),
      label: '$label: $value',
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tüm siteler', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xl,
              runSpacing: AppSpacing.md,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                figure(
                  'outstanding',
                  'Toplam açık borç',
                  formatTry(outstanding),
                  SpTone.neutral,
                ),
                figure(
                  'months',
                  'Kapatılmayı bekleyen ay',
                  '$months',
                  months > 0 ? SpTone.warning : SpTone.neutral,
                ),
                figure(
                  'blocked',
                  'Engelli site',
                  '$blocked',
                  blocked > 0 ? SpTone.danger : SpTone.neutral,
                ),
              ],
            ),
            if (byMonth.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              testId(
                'accountant_total_open_by_month',
                Text(
                  key: const Key('accountant_total_open_by_month'),
                  'Aylara göre açık: ${byMonth.entries.map((e) => '${e.key}: ${formatTry(e.value)}').join(' · ')}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The sites in the server's urgency order: cards, or a table when [compare]
/// is set and the screen is wide enough.
class AccountantBoardSites extends StatelessWidget {
  const AccountantBoardSites({
    super.key,
    required this.rows,
    required this.compare,
    required this.onOpen,
    required this.onClose,
  });

  final List<AccountantBoardRow> rows;
  final bool compare;

  /// Null while a site is being opened.
  final AccountantBoardAction? onOpen;
  final AccountantBoardAction? onClose;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        compare && constraints.maxWidth >= _tableWidth
        ? _table(context)
        : Column(children: [for (final row in rows) _card(context, row)]),
  );

  Widget _card(BuildContext context, AccountantBoardRow row) {
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(row.siteName, style: text.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            _debt(context, row, text.headlineSmall),
            if (_hasCollection(row)) ...[
              const SizedBox(height: AppSpacing.sm),
              _collection(context, row, showMonth: true),
            ],
            const SizedBox(height: AppSpacing.sm),
            _state(context, row),
            const SizedBox(height: AppSpacing.sm),
            _actions(row),
          ],
        ),
      ),
    );
  }

  Widget _table(BuildContext context) {
    final heading = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: AppColors.textSecondary(context));
    Widget line(List<Widget> cells) => Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, cell) in cells.indexed) ...[
            if (index > 0) const SizedBox(width: AppSpacing.md),
            Expanded(flex: const [3, 3, 4, 5, 3][index], child: cell),
          ],
        ],
      ),
    );
    return testId(
      'accountant_board_table',
      Card(
        key: const Key('accountant_board_table'),
        margin: EdgeInsets.zero,
        child: Column(
          children: [
            line([
              Text('Site', style: heading),
              Text('Açık borç', style: heading),
              Text('Ayın tahsilatı', style: heading),
              Text('Ay ve kapanış', style: heading),
              Text('İşlem', style: heading),
            ]),
            for (final row in rows) ...[
              const Divider(height: 1),
              line([
                Text(
                  row.siteName,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                _debt(context, row, Theme.of(context).textTheme.titleMedium),
                _hasCollection(row)
                    ? _collection(context, row, showMonth: false)
                    : const Text('—'),
                _state(context, row),
                _actions(row),
              ]),
            ],
          ],
        ),
      ),
    );
  }

  Widget _debt(
    BuildContext context,
    AccountantBoardRow row,
    TextStyle? amountStyle,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      testId(
        'accountant_outstanding_${row.siteId}',
        Text(
          formatTry(row.outstanding),
          style: amountStyle?.copyWith(fontWeight: FontWeight.bold),
        ),
        label: 'Açık borç ${formatTry(row.outstanding)}',
      ),
      Text(
        row.unitsInDebt == 0
            ? 'Borçlu daire yok'
            : '${row.unitsInDebt} daire borçlu',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      if ((row.monthOutstanding ?? Decimal.zero) > Decimal.zero)
        Text(
          '${row.periodName} açığı: ${formatTry(row.monthOutstanding!)}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      if (row.advanceBalance > Decimal.zero)
        Text(
          'Avans bakiyesi: ${formatTry(row.advanceBalance)}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
    ],
  );

  bool _hasCollection(AccountantBoardRow row) =>
      (row.monthAccrued ?? Decimal.zero) > Decimal.zero;

  Widget _collection(
    BuildContext context,
    AccountantBoardRow row, {
    required bool showMonth,
  }) {
    final accrued = row.monthAccrued ?? Decimal.zero;
    final collected = row.monthCollected ?? Decimal.zero;
    final amounts = '${formatTry(collected)} / ${formatTry(accrued)}';
    final label = showMonth ? '${row.periodName} tahsilatı: $amounts' : amounts;
    // The ratio only sizes the bar; the amounts stay decimals.
    final share = (collected.toDouble() / accrued.toDouble()).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: AppSpacing.xs),
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: share,
            minHeight: 6,
            color: AppColors.textSecondary(context),
            backgroundColor: AppColors.border(context),
          ),
        ),
      ],
    );
  }

  Widget _state(BuildContext context, AccountantBoardRow row) {
    final blocked = row.checklistStatus == AccountantChecklistStatus.blocked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        testId(
          'accountant_status_${row.siteId}',
          Text(
            accountantChecklistLabel(row),
            style: blocked
                ? TextStyle(color: SpTone.danger.foreground(context))
                : null,
          ),
          label: accountantChecklistLabel(row),
        ),
        if (row.waitingPeriods.length > 1)
          testId(
            'accountant_waiting_${row.siteId}',
            Text(
              'Bekleyen aylar: ${row.waitingPeriods.join(', ')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            if (row.openFindings.isNotEmpty)
              testId(
                'accountant_finding_${row.siteId}',
                SpStatusBadge(
                  label: 'Bulgu bildirildi: ${row.openFindings.join(', ')}',
                  tone: SpTone.danger,
                ),
              ),
            if (row.daysOverdue > 0)
              SpStatusBadge(label: _overdueLabel(row), tone: SpTone.warning),
            if (row.autoCloseDate != null)
              SpStatusBadge(
                // Past its day, the plan did not happen (#1718).
                label: row.daysOverdue > 0
                    ? _missedAutoCloseLabel(row)
                    : 'Otomatik kapanış ${_day(row.autoCloseDate!)}',
                tone: SpTone.neutral,
              ),
            if (row.waitingForAuditor)
              const SpStatusBadge(
                label: 'Denetçi bekliyor',
                tone: SpTone.neutral,
              ),
            if (row.yearEndDue != null)
              SpStatusBadge(
                label: '${row.yearEndDue} yıl sonu bekliyor',
                tone: SpTone.warning,
              ),
          ],
        ),
      ],
    );
  }

  Widget _actions(AccountantBoardRow row) => Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      if (row.closeAvailable)
        testId(
          'accountant_close_${row.siteId}',
          FilledButton(
            key: Key('accountant_close_${row.siteId}'),
            onPressed: onClose == null ? null : () => onClose!(row),
            child: const Text('Ayı kapat'),
          ),
        ),
      testId(
        'accountant_open_${row.siteId}',
        TextButton(
          key: Key('accountant_open_${row.siteId}'),
          onPressed: onOpen == null ? null : () => onOpen!(row),
          child: const Text('Siteyi aç'),
        ),
      ),
    ],
  );
}
