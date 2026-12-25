import '../../../../testing/test_id.dart';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../dashboard/dashboard_controller.dart';
import '../view_models/capital_projects_controller.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../components/app_fullscreen_page.dart';
import '../../../components/tr_formats.dart';

class TenantCapitalProjectsGuidance extends StatelessWidget {
  final List<CapitalProjectItem> projects;

  const TenantCapitalProjectsGuidance({super.key, required this.projects});

  static const guidance =
      'Demirbaş giderleri yasal olarak ev sahibinize aittir. Ödemeniz halinde kiradan düşebilirsiniz.';

  @override
  Widget build(BuildContext context) {
    if (projects.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        testId(
          'tenant_capital_projects',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Demirbaş Projeleri',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: AppColors.textPrimary(context),
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              for (final project in projects)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: testId(
                    'tenant_capital_project_${project.id}',
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surface(context),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border(context)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              project.title,
                              style: TextStyle(
                                color: AppColors.textPrimary(context),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const SpStatusBadge(
                            label: 'Kat Maliki Sorumluluğunda',
                            tone: SpTone.info,
                            icon: Icons.home_work_outlined,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        testId(
          'tenant_capital_guidance',
          const SpGuidanceCard(
            icon: Icons.gavel_outlined,
            title: 'Demirbaş giderleri hakkında',
            message: guidance,
            tone: SpTone.info,
            tonedBorder: true,
          ),
        ),
      ],
    );
  }
}

/// What a payment changes on the project screen.
typedef CapitalFlatPosition = ({
  Decimal outstandingBalance,
  List<DuesLiability> flatDues,
});

class ResidentCapitalProjectDetailsPage extends StatefulWidget {
  final ResidentCapitalProjectDetails details;
  final Decimal outstandingBalance;

  /// This flat's liabilities; the schedule shows its shares, never the site's.
  final List<DuesLiability> flatDues;

  /// Opens the screen where the resident picks the open installments to pay,
  /// and returns the flat's position once that screen closes.
  final Future<CapitalFlatPosition?> Function()? onPay;

  const ResidentCapitalProjectDetailsPage({
    super.key,
    required this.details,
    required this.outstandingBalance,
    this.flatDues = const [],
    this.onPay,
  });

  @override
  State<ResidentCapitalProjectDetailsPage> createState() =>
      _ResidentCapitalProjectDetailsPageState();
}

class _ResidentCapitalProjectDetailsPageState
    extends State<ResidentCapitalProjectDetailsPage> {
  late Decimal outstandingBalance = widget.outstandingBalance;
  late List<DuesLiability> flatDues = widget.flatDues;

  ResidentCapitalProjectDetails get details => widget.details;

  Future<void> _pay() async {
    final position = await widget.onPay!();
    if (!mounted || position == null) return;
    setState(() {
      outstandingBalance = position.outstandingBalance;
      flatDues = position.flatDues;
    });
  }

  /// Accrual names capital dues `<project title>: Taksit n/m`.
  DuesLiability? _dueFor(int installmentNumber) {
    final prefix = '${details.project.title}: Taksit $installmentNumber/';
    for (final due in flatDues) {
      if (due.period.startsWith(prefix)) return due;
    }
    return null;
  }

  Widget _installmentTile(
    BuildContext context,
    CapitalProjectInstallmentItem installment,
  ) {
    final due = _dueFor(installment.installmentNumber);
    final (label, tone, icon) = switch (due?.status) {
      DebtStatus.paid => ('Ödendi', SpTone.success, Icons.check_circle_outline),
      DebtStatus.overdue => (
        'Vadesi geçti',
        SpTone.danger,
        Icons.error_outline,
      ),
      null when !installment.isAccrued => (
        'Henüz tahakkuk etmedi',
        SpTone.neutral,
        Icons.schedule,
      ),
      null => ('Dairenize borç yok', SpTone.neutral, Icons.remove_circle_outline),
      _ => ('Ödeme bekliyor', SpTone.warning, Icons.schedule),
    };
    return ListTile(
      key: Key(
        'resident_capital_installment_${installment.installmentNumber}',
      ),
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: tone.accent(context)),
      title: Text('${installment.installmentNumber}. Taksit'),
      subtitle: Text(
        'Son ödeme: ${trDay(installment.dueDate.toIso8601String())}',
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (due != null) Text(formatTry(due.totalAmount)),
          SpStatusBadge(label: label, tone: tone),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final project = details.project;
    return AppFullscreenPage(
      title: project.title,
      leading: testId(
        'resident_capital_project_back',
        IconButton(
          key: const Key('resident_capital_project_back'),
          tooltip: 'Geri',
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          testId(
            'resident_capital_project_breakdown',
            Text(
              'Proje Detayları',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: AppColors.textPrimary(context),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              SpMetricValue(
                label: 'Proje Bütçesi',
                value: formatTry(project.totalBudget),
                tone: SpTone.accent,
              ),
              SpMetricValue(
                label: 'Dairenizin Kalan Borcu',
                value: formatTry(outstandingBalance),
                tone: SpTone.warning,
              ),
            ],
          ),
          if (project.description?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 16),
            Text(
              project.description!,
              style: TextStyle(color: AppColors.textSecondary(context)),
            ),
          ],
          const SizedBox(height: 20),
          Text(
            'Yüklenici Bilgileri',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: AppColors.textPrimary(context),
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          testId(
            'resident_capital_project_contractor',
            Text(
              project.contractorName?.trim().isNotEmpty == true
                  ? project.contractorName!
                  : 'Yüklenici bilgisi eklenmemiş.',
              style: TextStyle(color: AppColors.textPrimary(context)),
            ),
          ),
          if (project.contractorTaxNo?.trim().isNotEmpty == true)
            Text(
              'Vergi No: ${project.contractorTaxNo}',
              style: TextStyle(color: AppColors.textSecondary(context)),
            ),
          if (project.contractAmount != null)
            Text(
              'Sözleşme Tutarı: ${formatTry(project.contractAmount!)}',
              style: TextStyle(color: AppColors.textSecondary(context)),
            ),
          const SizedBox(height: 20),
          Text(
            'Taksit Takvimi',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: AppColors.textPrimary(context),
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          testId(
            'resident_capital_project_installments',
            Column(
              children: [
                for (final installment in details.installments)
                  _installmentTile(context, installment),
                if (details.installments.isEmpty)
                  const Text('Henüz taksit takvimi tanımlanmamış.'),
              ],
            ),
          ),
          if (widget.onPay != null && outstandingBalance > Decimal.zero) ...[
            const SizedBox(height: 16),
            testId(
              'resident_capital_project_pay',
              FilledButton.icon(
                key: const Key('resident_capital_project_pay'),
                onPressed: _pay,
                icon: const Icon(Icons.credit_card),
                label: const Text('Ödeme Yap'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
