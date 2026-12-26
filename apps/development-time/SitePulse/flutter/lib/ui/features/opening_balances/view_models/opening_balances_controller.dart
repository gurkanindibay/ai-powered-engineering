import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart';

import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';
import 'package:sitepulse_domain/domain/repositories/opening_balance_repository.dart';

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
