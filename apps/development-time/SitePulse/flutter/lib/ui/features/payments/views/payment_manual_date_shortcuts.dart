part of 'payment_tracking_page.dart';

/// Quick date buttons beside the collection date. Yesterday and last month
/// save paging the date picker back twice (#2261 UX7-18).
Widget paymentManualDateShortcuts({
  required DateTime siteToday,
  required ValueChanged<DateTime> onPick,
}) {
  final lastDay = DateTime(siteToday.year, siteToday.month, 0).day;
  return Wrap(
    spacing: AppSpacing.xs,
    children: [
      testId(
        'payment_manual_date_today',
        TextButton(
          key: const Key('payment_manual_date_today'),
          onPressed: () => onPick(siteToday),
          child: const Text('Bugün'),
        ),
      ),
      testId(
        'payment_manual_date_yesterday',
        TextButton(
          key: const Key('payment_manual_date_yesterday'),
          onPressed: () => onPick(siteToday.subtract(const Duration(days: 1))),
          child: const Text('Dün'),
        ),
      ),
      testId(
        'payment_manual_date_last_month',
        TextButton(
          key: const Key('payment_manual_date_last_month'),
          onPressed: () => onPick(
            DateTime(
              siteToday.year,
              siteToday.month - 1,
              siteToday.day > lastDay ? lastDay : siteToday.day,
            ),
          ),
          child: const Text('Geçen ay'),
        ),
      ),
    ],
  );
}
