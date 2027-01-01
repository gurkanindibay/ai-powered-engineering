part of 'resident_statement_page.dart';

extension _StatementTimelineRow on _DebtorCard {
  Widget _timelineRow(BuildContext context, StatementPeriodEntry entry) {
    final headerStyle = TextStyle(
      color: AppColors.textSecondary(context),
      fontSize: SpFontSize.caption,
    );
    final valueStyle = TextStyle(
      color: AppColors.textPrimary(context),
      fontSize: SpFontSize.caption,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget cell(String label, Decimal amount) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: headerStyle),
          Text(formatTry(amount), style: valueStyle),
        ],
      ),
    );
    return testId(
      'statement_period_${entry.dueId}',
      Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.surface(context),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.period,
                    style: TextStyle(
                      color: entry.cancelled
                          ? AppColors.textSecondary(context)
                          : AppColors.textPrimary(context),
                      fontSize: SpFontSize.body,
                      fontWeight: FontWeight.w600,
                      decoration: entry.cancelled
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                ),
                if (entry.cancelled)
                  const SpStatusBadge(label: 'İptal', tone: SpTone.danger),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                cell('Tahakkuk', entry.principalCharged),
                cell('Gecikme', entry.penaltyCharged),
                cell('Ödenen', entry.paid),
                cell('Kalan', entry.outstanding),
              ],
            ),
          ],
        ),
      ),
    );
  }

}
