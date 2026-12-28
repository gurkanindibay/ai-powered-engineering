part of 'payment_tracking_page.dart';

/// A flat row's "Tahsilat Gir" names that debtor's debts. A typed amount above
/// them is collected generally, so the rest becomes advance (#2080).
class _FlatDebts {
  _FlatDebts({required this.active, required this.owed});
  final bool active;
  final Decimal? owed;

  /// The amount and date the server said the named debts cannot take.
  String? beyond;

  bool collectsGenerally(String text, String autoText, DateTime date) {
    if (!active || text == autoText) return false;
    final amount = MoneyInput.parse(text).amount;
    final total = owed;
    return beyond == '$text|$date' ||
        (amount != null && total != null && amount > total);
  }
}

/// How the collection form writes an amount into its input.
String _amountInput(Decimal amount) =>
    amount.toStringAsFixed(2).replaceAll('.', ',');
