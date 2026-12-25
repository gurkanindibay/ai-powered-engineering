import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../components/app_fullscreen_page.dart';
import '../../components/audit_labels.dart';
import '../../components/sp_dialog_pages.dart';
import '../../components/tr_formats.dart';
import '../../design_system/sp_feedback.dart';
import '../../features/dues_governance/view_models/accrual_corrections_view_model.dart';
import '../../features/dues_governance/views/request_accrual_correction_page.dart';
import '../widgets/finance_hub_widgets.dart';
import 'adjustment_workflows.dart';

/// The liability a dispute is about, in the words both sides read.
String disputeLiability(DisputeItem d) => [
  if (d.period.isNotEmpty) d.period,
  if (d.expenseType.isNotEmpty) expenseTypeLabel(d.expenseType),
].join(' · ');

SpTone disputeTone(String status) => switch (status) {
  'OPEN' => SpTone.warning,
  'ACCEPTED' => SpTone.success,
  'REJECTED' => SpTone.danger,
  _ => SpTone.neutral,
};

/// The manager's dispute cards (#1862): who disputes which month for how much,
/// and after acceptance the correction or waiver that changes the debt.
class DisputeCards extends StatefulWidget {
  const DisputeCards({
    super.key,
    required this.disputes,
    required this.repository,
    required this.loadDues,
    required this.onDecide,
    required this.onRequested,
    this.siteId,
    this.correctionRepository,
  });

  final List<DisputeItem> disputes;
  final PaymentsPhase3Repository repository;
  final FinanceDueLookup loadDues;
  final Future<void> Function(DisputeItem dispute, bool accept, String note)
  onDecide;
  final VoidCallback onRequested;
  final String? siteId;
  final AccrualCorrectionRepository? correctionRepository;

  @override
  State<DisputeCards> createState() => _DisputeCardsState();
}

class _DisputeCardsState extends State<DisputeCards> {
  /// A site with an accountant files waivers through the accountant (CL-3).
  late final Future<bool> _accountantFiles = _loadAccountant();

  Future<bool> _loadAccountant() async {
    if (!widget.disputes.any(_debtCanChange)) return false;
    try {
      return (await widget.repository.siteMode()).hasAccountant;
    } catch (error) {
      // The server still enforces the rule; keep the action available.
      AppLogger.warn('Site mode could not be read: $error', tag: 'FinanceHub');
      return false;
    }
  }

  static bool _debtCanChange(DisputeItem d) =>
      d.status == 'ACCEPTED' && (d.openAmount ?? Decimal.zero) > Decimal.zero;

  Future<void> _decide(DisputeItem d, bool accept) async {
    final note = await showSpTextPrompt(
      context: context,
      title: accept ? 'İtirazı kabul et' : 'İtirazı reddet',
      label: 'Açıklama',
      message: 'Açıklama sakine gösterilir.',
    );
    if (note != null) await widget.onDecide(d, accept, note);
  }

  Future<void> _correct(DisputeItem d) async {
    final viewModel = AccrualCorrectionsViewModel(
      repository:
          widget.correctionRepository ??
          RepositoryRegistry.accrualCorrections(),
      siteId: widget.siteId,
    );
    await AppFullscreenPage.push<Object?>(
      context: context,
      builder: (_) => RequestAccrualCorrectionPage(
        viewModel: viewModel,
        initialUnitId: d.unitId,
        initialDueId: d.dueId,
      ),
    );
    viewModel.dispose();
    if (mounted) widget.onRequested();
  }

  Future<void> _waive(DisputeItem d) async {
    try {
      final statement = await widget.loadDues(d.unitId);
      final due = statement.debtors
          .expand((debtor) => debtor.openItems)
          .where((item) => item.dueId == d.dueId)
          .firstOrNull;
      if (!mounted) return;
      if (due == null) {
        SpToast.error(context, 'Bu borcun açık tutarı kalmadı.');
        return;
      }
      final kind = await showSpSelection<AdjustmentKind>(
        context: context,
        title: 'Talep türü',
        options: [
          if (due.penaltyOutstanding > Decimal.zero)
            AdjustmentKind.penaltyWaiver,
          if (due.principalOutstanding > Decimal.zero)
            AdjustmentKind.principalWriteOff,
        ],
        labelOf: adjustmentKindLabel,
      );
      if (kind == null || !mounted) return;
      final sent = await openAdjustmentForm(
        context,
        widget.repository,
        kind,
        due,
      );
      if (sent && mounted) widget.onRequested();
    } catch (error) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.disputes.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Text('İtiraz yok.'),
      );
    }
    return FutureBuilder<bool>(
      future: _accountantFiles,
      builder: (context, snapshot) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final d in widget.disputes) _card(d, snapshot.data),
        ],
      ),
    );
  }

  Widget _card(DisputeItem d, bool? accountantFiles) {
    final follow = _debtCanChange(d);
    return FinanceHubRow(
      id: 'dispute_${d.id}',
      title: [
        d.unitLabel,
        d.debtorName,
      ].where((part) => part.isNotEmpty).join(' · '),
      subtitle: [
        disputeLiability(d),
        'Gerekçe: ${d.reason}',
        if (d.resolutionNote != null) 'Karar notu: ${d.resolutionNote}',
        if (follow) 'Borç henüz değişmedi; düzeltme veya vazgeçme talebi açın.',
        if (follow && accountantFiles == true)
          'Vazgeçme ve silme taleplerini sitenin muhasebecisi açar.',
      ].where((line) => line.isNotEmpty).join('\n'),
      amount: d.openAmount,
      badge: SpStatusBadge(
        label: recordStatusLabel(d.status),
        tone: disputeTone(d.status),
      ),
      actions: [
        if (d.status == 'OPEN') ...[
          FinanceHubAction(
            'dispute_accept_${d.id}',
            'Kabul et',
            () => _decide(d, true),
          ),
          FinanceHubAction(
            'dispute_reject_${d.id}',
            'Reddet',
            () => _decide(d, false),
          ),
        ],
        if (follow) ...[
          FinanceHubAction(
            'dispute_correct_${d.id}',
            'Düzeltme talebi aç',
            () => _correct(d),
          ),
          if (accountantFiles == false)
            FinanceHubAction(
              'dispute_waive_${d.id}',
              'Vazgeçme veya silme talebi aç',
              () => _waive(d),
            ),
        ],
      ],
    );
  }
}
