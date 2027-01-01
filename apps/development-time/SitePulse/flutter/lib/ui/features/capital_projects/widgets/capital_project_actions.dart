import '../../../../testing/test_id.dart';

import 'package:flutter/material.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../components/sp_dialog_pages.dart';

import '../view_models/capital_projects_controller.dart';
import '../views/cancel_capital_project_page.dart';
import '../views/capital_project_wizard_page.dart';
import '../views/record_disbursement_page.dart';

/// Edit and cancel buttons of the selected capital project.
class CapitalProjectActions extends StatelessWidget {
  const CapitalProjectActions({
    super.key,
    required this.controller,
    required this.project,
  });

  final CapitalProjectsController controller;
  final CapitalProjectItem project;

  void _edit(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<Object?>(
        builder: (_) => CapitalProjectWizardPage(
          existing: project,
          existingInstallments: controller.capitalInstallments,
          updateCapitalProject: (draft, decision) =>
              controller.updateCapitalProject(project.id, draft, decision),
        ),
      ),
    );
  }

  void _cancel(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<Object?>(
        builder: (_) => CancelCapitalProjectPage(
          project: project,
          cancelProject: (reason) =>
              controller.cancelCapitalProject(project.id, reason),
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

/// Budget and installment count shown in the project header.
abstract final class CapitalProjectBudget {
  static Widget column(
    BuildContext context,
    CapitalProjectItem project,
    CrossAxisAlignment align,
  ) => Column(
    crossAxisAlignment: align,
    children: [
      Text(
        'Bütçe: ${formatTry(project.totalBudget)}',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 15,
          color: AppColors.textPrimary(context),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        '${project.installmentsCount} Taksit',
        style: TextStyle(
          color: AppColors.textSecondary(context),
          fontSize: Theme.of(context).textTheme.bodySmall!.fontSize,
        ),
      ),
    ],
  );
}

Future<void> exportCapitalProjectAudit(
  BuildContext context,
  Future<List<int>?> Function(String projectId) export,
  bool Function(String filename, List<int> bytes) saveExport,
  String projectId,
) async {
  final bytes = await export(projectId);
  if (!context.mounted) return;
  final saved =
      bytes != null &&
      saveExport('capital-project-$projectId-audit.csv', bytes);
  if (saved) {
    SpToast.success(context, 'Denetim raporu indirildi.');
  } else {
    SpToast.error(context, 'Denetim raporu dışa aktarılamadı.');
  }
}

void openCapitalDisbursement(
  BuildContext context,
  CapitalProjectItem? activeProject,
  RecordCapitalDisbursementCallback record,
  String projectId,
) {
  ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
  showSpSheetPage<Object?>(
    context: context,
    title: 'Müteahhit Hakediş / İlerleme Ödemesi',
    backgroundColor: AppColors.card(context),
    builder: (_) => RecordDisbursementModal(
      activeProject: activeProject,
      recordCapitalDisbursement: record,
      projectId: projectId,
    ),
  );
}

Future<CapitalProjectItem?> openCapitalProjectWizard(
  BuildContext context, {
  required CreateCapitalProjectCallback createProject,
  required Iterable<String> siteUnitIds,
  required CapitalProjectItem? activeProject,
}) {
  final siteUnits = siteUnitIds.toSet().length;
  final projectUnits = activeProject?.totalUnitsCount ?? 0;
  ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
  return Navigator.of(context).push<CapitalProjectItem>(
    MaterialPageRoute<CapitalProjectItem>(
      builder: (_) => CapitalProjectWizardPage(
        createCapitalProject: createProject,
        unitCount: siteUnits > 0
            ? siteUnits
            : (projectUnits > 0 ? projectUnits : null),
      ),
    ),
  );
}
