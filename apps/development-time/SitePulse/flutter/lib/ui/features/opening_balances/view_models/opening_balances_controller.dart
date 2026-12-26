import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart';

import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';
import 'package:sitepulse_domain/domain/repositories/opening_balance_repository.dart';

import '../widgets/opening_labels.dart';

/// The draft being edited, and the calls that save and confirm it.
class OpeningBalancesController extends ChangeNotifier {
  OpeningBalancesController(this.repository, {required this.today});

  final OpeningBalanceRepository repository;
  final DateTime today;

  OpeningBalances? data;
  String? error;
  bool busy = false;

  DateTime? openingDate;
  Decimal cash = Decimal.zero;
  Decimal bank = Decimal.zero;
  Decimal reserve = Decimal.zero;
  Decimal vendorPayables = Decimal.zero;
  List<OpeningLine> lines = [];

  List<OpeningUnit> get units => data?.units ?? const [];

  List<OpeningLine> linesOf(String unitId) =>
      lines.where((line) => line.unitId == unitId).toList();

  /// Debts the chosen opening date no longer allows: the server takes a debt
  /// only when its due date and its month are both before that date.
  List<OpeningLine> get lateDebts {
    final date = openingDate;
    if (date == null) return const [];
    bool late(DateTime? day) => day != null && !day.isBefore(date);
    return [
      for (final line in lines)
        if (line.isDebt &&
            (late(line.dueDate) ||
                late(DateTime.tryParse('${line.periodKey}-01'))))
          line,
    ];
  }

  /// Names the flats of [lateDebts]; null when there are none.
  String? get lateDebtHint {
    final ids = {for (final line in lateDebts) line.unitId};
    if (ids.isEmpty) return null;
    final flats = [
      for (final unit in units)
        if (ids.contains(unit.unitId)) openingUnitLabel(unit),
    ];
    return 'Vadesi veya ayı açılış tarihinden önce olmayan borç satırları var: '
        '${flats.join(', ')}. Daire adımında silip yeniden girin veya açılış '
        'tarihini değiştirin.';
  }

  OpeningDraft get draft => OpeningDraft(
    openingDate: openingDate ?? DateTime(today.year, today.month, 1),
    cash: cash,
    bank: bank,
    reserve: reserve,
    vendorPayables: vendorPayables,
    lines: lines,
  );

  void setDate(DateTime date) {
    openingDate = date;
    notifyListeners();
  }

  /// Replaces every line of the flats in [byUnit].
  void replaceLines(Map<String, List<OpeningLine>> byUnit) {
    lines = [
      ...lines.where((line) => !byUnit.containsKey(line.unitId)),
      for (final unitLines in byUnit.values) ...unitLines,
    ];
    notifyListeners();
  }

  Future<bool> load() =>
      _run('load', () async => _adopt(await repository.load()));

  Future<bool> save() =>
      _run('save', () async => _adopt(await repository.saveDraft(draft)));

  /// Saves what is on screen, then posts it.
  Future<bool> confirm() => _run('confirm', () async {
    _adopt(await repository.saveDraft(draft));
    _adopt(await repository.confirm());
  });

  Future<bool> correct(OpeningCorrectionRequest request) =>
      _run('correct', () async => _adopt(await repository.correct(request)));

  void _adopt(OpeningBalances loaded) {
    data = loaded;
    final stored = loaded.draft;
    if (stored == null) return;
    openingDate = stored.openingDate;
    cash = stored.cash;
    bank = stored.bank;
    reserve = stored.reserve;
    vendorPayables = stored.vendorPayables;
    lines = List.of(stored.lines);
  }

  Future<bool> _run(String action, Future<void> Function() body) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await body();
      return true;
    } catch (e, stack) {
      AppLogger.error(
        'Opening balance $action failed',
        error: e,
        stackTrace: stack,
      );
      error = AppStrings.userErrorMessage(e);
      return false;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }
}
