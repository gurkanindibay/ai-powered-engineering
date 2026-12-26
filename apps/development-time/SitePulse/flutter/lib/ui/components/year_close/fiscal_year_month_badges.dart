part of 'fiscal_year_page.dart';

/// One state badge per month of the fiscal year.
class _MonthBadges extends StatelessWidget {
  const _MonthBadges({required this.months});

  final List<FiscalYearMonth> months;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final month in months)
        SpStatusBadge(
          label:
              '${periodKeyLabel(month.periodKey)} · '
              '${month.beforeStart ? 'Sistem öncesi' : monthStateLabel(month.status)}'
              '${month.reviewStatus == 'REVIEWED' ? ' · incelendi' : ''}',
          tone: month.isClosed ? SpTone.success : SpTone.neutral,
        ),
    ],
  );
}
