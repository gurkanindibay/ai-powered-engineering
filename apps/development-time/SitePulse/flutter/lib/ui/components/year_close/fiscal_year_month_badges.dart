part of 'fiscal_year_page.dart';

/// One state badge per month of the fiscal year.
class _MonthBadges extends StatelessWidget {
  const _MonthBadges({required this.months});

  final List<FiscalYearMonth> months;

  @override
  Widget build(BuildContext context) {
    final beforeStart = months.where((month) => month.beforeStart).toList();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (beforeStart.isNotEmpty)
          SpStatusBadge(
            label: 'Sistem öncesi (${beforeStart.length} ay)',
            tone: SpTone.neutral,
          ),
        for (final month in months.where((month) => !month.beforeStart))
          SpStatusBadge(
            label:
                '${periodKeyLabel(month.periodKey)} · '
                '${monthStateLabel(month.status)}'
                '${month.reviewStatus == 'REVIEWED' ? ' · incelendi' : ''}',
            tone: month.isClosed ? SpTone.success : SpTone.neutral,
          ),
      ],
    );
  }
}
