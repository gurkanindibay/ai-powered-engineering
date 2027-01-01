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
      'Sizin yapmanız gereken bir ödeme yok: demirbaş giderleri yasal olarak ev sahibinize aittir.';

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

  /// Optional callback passing a specific installment due id to preselect.
  final Future<CapitalFlatPosition?> Function(String dueId)? onPayInstallment;

  const ResidentCapitalProjectDetailsPage({
    super.key,
    required this.details,
    required this.outstandingBalance,
    this.flatDues = const [],
    this.onPay,
    this.onPayInstallment,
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

  Future<void> _pay([String? dueId]) async {
    final CapitalFlatPosition? position;
    if (dueId != null && widget.onPayInstallment != null) {
      position = await widget.onPayInstallment!(dueId);
    } else if (widget.onPay != null) {
      position = await widget.onPay!();
    } else {
      return;
    }
    if (!mounted || position == null) return;
    setState(() {
      outstandingBalance = position!.outstandingBalance;
      flatDues = position.flatDues;
    });
  }

  /// Returns the first accrued installment with both a matching positive
  /// principal due and a positive installment budget.
  (DuesLiability, CapitalProjectInstallmentItem)? _accruedShareAnchor() {
    for (final inst in details.installments) {
      final due = _dueFor(inst.installmentNumber);
      if (due != null &&
          due.principalAmount > Decimal.zero &&
          inst.installmentBudget > Decimal.zero) {
        return (due, inst);
      }
    }
    return null;
  }

  /// Estimates the flat's total project share from actual budgets
  /// (`accruedPrincipal * totalBudget / accruedInstallmentBudget`) or equal split.
  (Decimal, String)? _flatTotalShare() {
    final project = details.project;
    final anchor = _accruedShareAnchor();
    if (anchor != null && project.totalBudget > Decimal.zero) {
      final (due, inst) = anchor;
      final share =
          (due.principalAmount * project.totalBudget / inst.installmentBudget)
              .toDecimal(scaleOnInfinitePrecision: 12)
              .round(scale: 2);
      return (
        share,
        'Dairenizin toplam payı, tahakkuk eden taksit borcu '
            '(${formatTry(due.principalAmount)}) üzerinden hesaplandı.',
      );
    }
    if (project.allocationBasis != 'BY_LAND_SHARE' &&
        project.totalUnitsCount > 0 &&
        project.totalBudget > Decimal.zero) {
      final share =
          (project.totalBudget / Decimal.fromInt(project.totalUnitsCount))
              .toDecimal(scaleOnInfinitePrecision: 12)
              .round(scale: 2);
      return (share, 'Eşit paylaşım (${project.totalUnitsCount} daire)');
    }
    return null;
  }

  Decimal? _estimatedAmountFor(CapitalProjectInstallmentItem installment) {
    if (installment.installmentBudget <= Decimal.zero) return null;
    final anchor = _accruedShareAnchor();
    if (anchor != null) {
      final (due, inst) = anchor;
      return (due.principalAmount *
              installment.installmentBudget /
              inst.installmentBudget)
          .toDecimal(scaleOnInfinitePrecision: 12)
          .round(scale: 2);
    }
    final project = details.project;
    if (project.allocationBasis != 'BY_LAND_SHARE' &&
        project.totalUnitsCount > 0) {
      return (installment.installmentBudget /
              Decimal.fromInt(project.totalUnitsCount))
          .toDecimal(scaleOnInfinitePrecision: 12)
          .round(scale: 2);
    }
    return null;
  }

  /// What the flat still has to pay over the whole project: the accrued
  /// balance plus the estimated shares of installments not accrued yet.
  Decimal _remainingShare() => details.installments.fold(
    outstandingBalance,
    (total, inst) => !inst.isAccrued && _dueFor(inst.installmentNumber) == null
        ? total + (_estimatedAmountFor(inst) ?? Decimal.zero)
        : total,
  );

  String? _firstUnpaidDueId() {
    for (final inst in details.installments) {
      final due = _dueFor(inst.installmentNumber);
      if (due != null && due.status != DebtStatus.paid && due.id.isNotEmpty) {
        return due.id;
      }
    }
    return null;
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
      null => (
        'Dairenize borç yok',
        SpTone.neutral,
        Icons.remove_circle_outline,
      ),
      _ => ('Ödeme bekliyor', SpTone.warning, Icons.schedule),
    };
    final estimated = due == null && !installment.isAccrued
        ? _estimatedAmountFor(installment)
        : null;
    final canPayThis =
        due != null &&
        due.status != DebtStatus.paid &&
        due.id.isNotEmpty &&
        widget.onPayInstallment != null;
    return testId(
      'resident_capital_installment_${installment.installmentNumber}',
      ListTile(
        key: Key(
          'resident_capital_installment_${installment.installmentNumber}',
        ),
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: tone.accent(context)),
        title: Text('${installment.installmentNumber}. Taksit'),
        subtitle: Text(
          'Son ödeme: ${trDay(installment.dueDate.toIso8601String())}',
        ),
        onTap: canPayThis ? () => _pay(due.id) : null,
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (due != null)
              // A settled due has nothing left to pay; show what was charged.
              Text(
                formatTry(
                  due.status == DebtStatus.paid
                      ? due.principalAmount
                      : due.totalAmount,
                ),
              )
            else if (estimated != null)
              Text('Tahmini ${formatTry(estimated)}'),
            SpStatusBadge(label: label, tone: tone),
          ],
        ),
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
          Builder(
            builder: (context) {
              final flatShare = _flatTotalShare();
              return Wrap(
                spacing: 24,
                runSpacing: 12,
                children: [
                  SpMetricValue(
                    label: 'Proje Bütçesi',
                    value: formatTry(project.totalBudget),
                    tone: SpTone.accent,
                  ),
                  if (flatShare != null)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SpMetricValue(
                          label: 'Dairenizin Toplam Payı',
                          value: formatTry(flatShare.$1),
                          tone: SpTone.info,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          flatShare.$2,
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  SpMetricValue(
                    label: 'Tahakkuk Eden Borç',
                    value: formatTry(outstandingBalance),
                    tone: SpTone.warning,
                  ),
                  if (flatShare != null)
                    SpMetricValue(
                      label: 'Ödenmemiş taksit borcu',
                      value: formatTry(_remainingShare()),
                      tone: SpTone.warning,
                    ),
                ],
              );
            },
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
          if ((widget.onPay != null || widget.onPayInstallment != null) &&
              outstandingBalance > Decimal.zero) ...[
            const SizedBox(height: 16),
            testId(
              'resident_capital_project_pay',
              FilledButton.icon(
                key: const Key('resident_capital_project_pay'),
                onPressed: () => _pay(_firstUnpaidDueId()),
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
