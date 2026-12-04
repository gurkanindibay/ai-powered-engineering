import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/unit_state.dart';

void main() {
  final fixture = json.decode(
    File('../harness/fixtures/architecture_contract_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  test('occupancy DTO golden parses with Dart fromJson', () {
    final state = UnitOccupancyState.fromJson(
      fixture['occupancy'] as Map<String, dynamic>,
    );

    expect(state.ownership, 'OWNED');
    expect(state.occupancy, OccupancyStatus.tenantOccupied);
    expect(state.owners.single.fullName, 'Ada Lovelace');
    expect(state.occupantName, 'Grace Hopper');
    expect(state.allowedCommands, [OccupancyCommand.moveOut, OccupancyCommand.replaceTenant]);
  });

  test('financial DTO golden parses to exact Decimal amounts', () {
    final share = BudgetUnitShare.fromJson(
      fixture['budget_unit_share'] as Map<String, dynamic>,
    );

    expect(share.unitId, 'U-17');
    expect(share.annualAmount, Decimal.parse('1200.00'));
    expect(share.monthlyAmount, Decimal.parse('100.00'));
  });
}
