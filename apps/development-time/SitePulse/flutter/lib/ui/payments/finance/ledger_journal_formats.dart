import 'package:decimal/decimal.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';

/// The entry total, with its direction on the flat's receivable account (120).
String journalAmount(FinanceJournalEntry entry) {
  var total = Decimal.zero;
  var receivable = Decimal.zero;
  for (final line in entry.lines) {
    total += line.debit;
    if (line.code == '120') receivable += line.debit - line.credit;
  }
  final direction = receivable > Decimal.zero
      ? 'Borç '
      : receivable < Decimal.zero
      ? 'Alacak '
      : '';
  return '$direction${formatTry(total)}';
}

/// Flat labels such as `A Blok D:10` by block, then by number.
int compareFlatLabels(String a, String b) {
  final number = RegExp(r'\d+$');
  final first = number.firstMatch(a), second = number.firstMatch(b);
  if (first == null || second == null) return a.compareTo(b);
  final block = a.substring(0, first.start).compareTo(b.substring(0, second.start));
  return block != 0
      ? block
      : int.parse(first[0]!).compareTo(int.parse(second[0]!));
}
