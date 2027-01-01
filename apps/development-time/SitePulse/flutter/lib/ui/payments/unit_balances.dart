import 'package:decimal/decimal.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../repository_registry.dart';

/// Open debt and today's reminders per unit, from the collections workspace.
class UnitBalances {
  final Map<String, Map<String, Decimal>> _byUnit = {};
  final Map<String, Map<String, Map<int, Decimal>>> _personByUnitRole = {};
  final Map<String, Map<String, Decimal>> _unattributedByUnitRole = {};
  final Set<String> _personRows = {};
  final Map<String, String> _unitLabels = {};
  final Set<String> _remindedToday = {};

  static const Map<String, List<String>> _relationRoles = {
    'TENANT': ['TENANT'],
    'OWNER': ['OWNER'],
    'OCCUPANT_OWNER': ['OWNER', 'TENANT'],
  };

  UnitBalances(CollectionsWorkspaceData data) {
    for (final row in data.rows) {
      final roles = _byUnit.putIfAbsent(row.unitId, () => {});
      roles[row.debtorType] =
          (roles[row.debtorType] ?? Decimal.zero) + row.totalOutstanding;
      if (row.unitLabel.isNotEmpty) {
        _unitLabels[row.unitId] = row.unitLabel;
      }
      if (row.personBalances.isNotEmpty) {
        _personRows.add(_rowKey(row.unitId, row.debtorType));
        final byRole = _personByUnitRole.putIfAbsent(row.unitId, () => {});
        final byPerson = byRole.putIfAbsent(row.debtorType, () => {});
        final unattributed = _unattributedByUnitRole.putIfAbsent(
          row.unitId,
          () => {},
        );
        for (final balance in row.personBalances) {
          final personId = balance.personId;
          if (personId == null) {
            unattributed[row.debtorType] =
                (unattributed[row.debtorType] ?? Decimal.zero) +
                balance.totalOutstanding;
          } else {
            byPerson[personId] =
                (byPerson[personId] ?? Decimal.zero) + balance.totalOutstanding;
          }
        }
      }
      final last = row.lastReminderOn;
      if (last != null && last.startsWith(data.asOfDate)) {
        _remindedToday.add('${row.unitId}|${row.debtorType}');
      }
    }
  }

  String _rowKey(String unitId, String debtorType) => '$unitId|$debtorType';

  /// What a role owes on [unitId]. Kept for payloads that only carry role
  /// totals; people screens use [forPerson] when the person is known.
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

  /// What [personId] owes on [unitId] in the capacity of [relation].
  ///
  /// Uses the workspace's per-person breakdown, so a former owner keeps the
  /// charge accrued while they were liable and the buyer only gets their own
  /// (#2255). [active] allows a historical relation to show its own debt
  /// without receiving today's unattributed charges.
  Decimal? forPerson(
    String unitId,
    int personId,
    String relation, {
    bool active = true,
  }) {
    final roles = _relationRoles[relation];
    if (roles == null) return null;
    var total = Decimal.zero;
    var attributed = false;
    final byRole = _personByUnitRole[unitId];
    for (final role in roles) {
      if (!_personRows.contains(_rowKey(unitId, role))) continue;
      attributed = true;
      total += byRole?[role]?[personId] ?? Decimal.zero;
      if (active) {
        total += _unattributedByUnitRole[unitId]?[role] ?? Decimal.zero;
      }
    }
    if (attributed) {
      if (total > Decimal.zero || active) return total;
      return null;
    }
    return active ? forRelation(unitId, relation) : null;
  }

  /// Every unit where [personId] still owes money, including units they no
  /// longer own or rent, using the label the workspace reports.
  List<({String unitId, String label, Decimal owed})> outstandingUnitsForPerson(
    int personId,
  ) {
    final units = <({String unitId, String label, Decimal owed})>[];
    for (final unit in _personByUnitRole.entries) {
      var total = Decimal.zero;
      for (final byPerson in unit.value.values) {
        total += byPerson[personId] ?? Decimal.zero;
      }
      if (total <= Decimal.zero) continue;
      units.add((
        unitId: unit.key,
        label: _unitLabels[unit.key] ?? unit.key,
        owed: total,
      ));
    }
    return units;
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
