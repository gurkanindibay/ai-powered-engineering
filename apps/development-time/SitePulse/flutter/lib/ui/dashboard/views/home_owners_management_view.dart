import 'package:flutter/material.dart';

import '../../residents/owners_residents_module_page.dart';
import '../../residents/resident_directory.dart';
import '../dashboard_controller.dart';

export '../../residents/resident_directory.dart' show ResidentDirectoryFilters;

/// The site manager's directory of owners and residents, backed by the unified
/// [OwnersResidentsModulePage] workspace.
class HomeOwnersManagementView extends StatelessWidget {
  final DashboardController controller;
  final ResidentDirectoryFilters filters;
  final VoidCallback onAddResident;
  final VoidCallback onManageHouseTypes;
  final String? initialUnitId;

  const HomeOwnersManagementView({
    super.key,
    required this.controller,
    required this.filters,
    required this.onAddResident,
    required this.onManageHouseTypes,
    this.initialUnitId,
  });

  @override
  Widget build(BuildContext context) {
    return OwnersResidentsModulePage(
      controller: controller,
      filters: filters,
      initialUnitId: initialUnitId,
      onAddResident: onAddResident,
      onManageHouseTypes: onManageHouseTypes,
    );
  }
}
