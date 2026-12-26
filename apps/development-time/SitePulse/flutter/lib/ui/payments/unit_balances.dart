import 'package:decimal/decimal.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../repository_registry.dart';

/// Open debt and today's reminders per unit, from the collections workspace.
class UnitBalances {
  final Map<String, Map<String, Decimal>> _byUnit = {};
  final Set<String> _remindedToday = {};

  UnitBalances(CollectionsWorkspaceData data) {
    for (final row in data.rows) {
      final roles = _byUnit.putIfAbsent(row.unitId, () => {});
      roles[row.debtorType] =
          (roles[row.debtorType] ?? Decimal.zero) + row.totalOutstanding;
      final last = row.lastReminderOn;
      if (last != null && last.startsWith(data.asOfDate)) {
        _remindedToday.add('${row.unitId}|${row.debtorType}');
      }
    }
  }

  /// What a person owes on [unitId] in the capacity of [relation]. A tenant sees
  /// only tenant debt and an owner only owner debt; `null` for a household
  /// member, who owes nothing themselves.
  Decimal? forRelation(String unitId, String relation) {
    final roles = _byUnit[unitId] ?? const <String, Decimal>{};
    return switch (relation) {
      'TENANT' => roles['TENANT'] ?? Decimal.zero,
      'OWNER' => roles['OWNER'] ?? Decimal.zero,
      'OCCUPANT_OWNER' => roles.values.fold<Decimal>(
        Decimal.zero,
        (sum, value) => sum + value,
      ),
      _ => null,
    };
  }

  bool remindedToday(String unitId, [String? debtorType]) => debtorType == null
      ? _remindedToday.any((key) => key.startsWith('$unitId|'))
      : _remindedToday.contains('$unitId|$debtorType');
}

/// Loads balances; `null` when the server refuses or cannot be reached, so
/// screens simply show no balance instead of a wrong one.
Future<UnitBalances?> loadUnitBalances([
  PaymentsPhase3Repository? repository,
]) async {
  try {
    final repo = repository ?? RepositoryRegistry.paymentsPhase3();
    return UnitBalances(await repo.collectionsWorkspace());
  } catch (error) {
    AppLogger.warn(
      'Unit balances unavailable',
      tag: 'UnitBalances',
      error: error,
    );
    return null;
  }
}
