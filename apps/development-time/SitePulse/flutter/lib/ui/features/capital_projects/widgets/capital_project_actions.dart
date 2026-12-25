import '../../../../testing/test_id.dart';

import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../dashboard/dashboard_controller.dart';
import '../views/cancel_capital_project_page.dart';
import '../views/capital_project_wizard_page.dart';

/// Edit and cancel buttons of the selected capital project.
class CapitalProjectActions extends StatelessWidget {
  const CapitalProjectActions({
    super.key,
    required this.controller,
    required this.project,
  });

  final DashboardController controller;
  final CapitalProjectItem project;

  void _edit(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<Object?>(
        builder: (_) => CapitalProjectWizardPage(
          existing: project,
          existingInstallments: controller.capitalInstallments,
          updateCapitalProject: (draft, decision) => controller
              .capitalProjectsController
              .updateCapitalProject(project.id, draft, decision),
        ),
      ),
    );
  }

  void _cancel(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<Object?>(
        builder: (_) => CancelCapitalProjectPage(
          project: project,
          cancelProject: (reason) => controller.capitalProjectsController
              .cancelCapitalProject(project.id, reason),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        testId(
          'btn_edit_capital_project',
          IconButton(
            key: const Key('btn_edit_capital_project'),
            tooltip: 'Projeyi Düzenle',
            onPressed: () => _edit(context),
            icon: const Icon(Icons.edit_outlined, size: 18),
          ),
        ),
        testId(
          'btn_cancel_capital_project',
          IconButton(
            key: const Key('btn_cancel_capital_project'),
            tooltip: 'Projeyi İptal Et',
            onPressed: () => _cancel(context),
            icon: const Icon(Icons.block, size: 18),
          ),
        ),
      ],
    );
  }
}
