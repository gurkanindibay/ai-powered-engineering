import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/testing/test_id.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/components/step_up_prompt.dart';
import 'package:sitepulse/ui/design_system/sp_error_state.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse/ui/design_system/sp_filter_chip.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_skeleton.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';

import '../view_models/accrual_corrections_view_model.dart';
import '../widgets/accrual_correction_card.dart';
import 'bulk_tariff_correction_page.dart';
import 'correction_owed_copy.dart';
import 'request_accrual_correction_page.dart';

/// Full-screen manager workflow for accrual corrections (`STORY-07-11`) and
/// closed-period bulk tariff corrections (`EC-6`).
class AccrualCorrectionsPage extends StatelessWidget {
  final String? siteId;
  final String siteName;
  final bool readOnly;
  final bool canBulkTariff;
  final AccrualCorrectionRepository? repository;
  final PersonRepository? personRepository;
  final AccrualCorrectionsViewModel? viewModel;

  const AccrualCorrectionsPage({
    super.key,
    required this.siteName,
    this.siteId,
    this.readOnly = false,
    this.canBulkTariff = false,
    this.repository,
    this.personRepository,
    this.viewModel,
  });

  @override
  Widget build(BuildContext context) {
    return AppFullscreenPage(
      title: 'Tahakkuk Düzeltmeleri',
      subtitle: siteName,
      icon: Icon(
        Icons.published_with_changes_outlined,
        color: SpTone.info.accent(context),
      ),
      child: AccrualCorrectionsView(
        siteId: siteId,
        readOnly: readOnly,
        canBulkTariff: canBulkTariff,
        repository: repository,
        personRepository: personRepository,
        viewModel: viewModel,
      ),
    );
  }
}

/// Embeddable accrual corrections workspace (used by [AccrualCorrectionsPage]
/// and `FinanceHubView`).
class AccrualCorrectionsView extends StatefulWidget {
  final String? siteId;
  final bool readOnly;
  final bool canBulkTariff;
  final AccrualCorrectionRepository? repository;
  final PersonRepository? personRepository;
  final AccrualCorrectionsViewModel? viewModel;

  const AccrualCorrectionsView({
    super.key,
    this.siteId,
    this.readOnly = false,
    this.canBulkTariff = false,
    this.repository,
    this.personRepository,
    this.viewModel,
  });

  @override
  State<AccrualCorrectionsView> createState() => _AccrualCorrectionsViewState();
}

class _AccrualCorrectionsViewState extends State<AccrualCorrectionsView> {
  late final AccrualCorrectionsViewModel _viewModel;
  late final bool _ownsViewModel;

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel =
        widget.viewModel ??
        AccrualCorrectionsViewModel(
          repository:
              widget.repository ?? RepositoryRegistry.accrualCorrections(),
          siteId: widget.siteId,
        );
    Future.microtask(_viewModel.load);
  }

  @override
  void dispose() {
    if (_ownsViewModel) _viewModel.dispose();
    super.dispose();
  }

  PersonRepository? _resolvePersonRepository() {
    if (widget.personRepository != null) return widget.personRepository;
    try {
      return RepositoryRegistry.person();
    } catch (_) {
      return null;
    }
  }

  Future<void> _openNewRequest() async {
    await AppFullscreenPage.push<AccrualCorrection>(
      context: context,
      builder: (_) => RequestAccrualCorrectionPage(
        viewModel: _viewModel,
        personRepository: _resolvePersonRepository(),
      ),
    );
  }

  Future<void> _openBulkTariff() async {
    await AppFullscreenPage.push<void>(
      context: context,
      builder: (_) => BulkTariffCorrectionPage(viewModel: _viewModel),
    );
  }

  Future<void> _pickKindFilter() async {
    const allKey = '__ALL__';
    final options = [
      allKey,
      ...AccrualCorrectionKind.values.map((k) => k.apiValue),
    ];
    final chosen = await showSpSelection<String>(
      context: context,
      title: 'Düzeltme Türü Filtresi',
      options: options,
      labelOf: (v) {
        if (v == allKey) return 'Tüm türler';
        return AccrualCorrectionKind.tryParse(v)?.labelTr ?? v;
      },
      selected: _viewModel.kindFilter ?? allKey,
      idOf: (v) => 'correction_kind_filter_$v',
    );
    if (chosen == null) return;
    _viewModel.setKindFilter(chosen == allKey ? null : chosen);
  }

  Future<void> _approve(AccrualCorrection correction) async {
    final owed = correctionOwedSummary(correction);
    final message = [
      correctionApprovalSummary(correction),
      if (owed.isNotEmpty) owed,
      'Onaylandığında ilgili borç ve defter kayıtları güncellenecektir.',
    ].join('\n\n');
    final confirmed = await showSpConfirmDialog(
      context,
      title: 'Düzeltmeyi Onayla',
      message: message,
      confirmLabel: 'Onayla',
    );
    if (!confirmed || !mounted) return;
    await _runDecision(
      correction.id,
      approve: true,
      successMessage: 'Düzeltme onaylandı.',
    );
  }

  Future<void> _reject(AccrualCorrection correction) async {
    final own = correction.isOwnRequest;
    final note = await showSpTextPrompt(
      context: context,
      title: own ? 'Düzeltmeyi geri çek' : 'Düzeltmeyi Reddet',
      label: own ? 'Geri çekme gerekçesi' : 'Red gerekçesi',
      message: own
          ? 'Geri çekme nedenini belirtin.'
          : 'Reddetme nedenini belirtin.',
      minLength: 1,
    );
    if (note == null || !mounted) return;
    await _runDecision(
      correction.id,
      approve: false,
      note: note,
      successMessage: own ? 'Düzeltme geri çekildi.' : 'Düzeltme reddedildi.',
    );
  }

  Future<void> _runDecision(
    int id, {
    required bool approve,
    String? note,
    required String successMessage,
  }) async {
    try {
      await _viewModel.decideCorrection(id, approve: approve, note: note);
      if (mounted) SpToast.success(context, successMessage);
    } on ApiException catch (error) {
      if (error.code == 'STEP_UP_REQUIRED' && mounted) {
        final verified = await showStepUpPrompt(
          context,
          reason: 'Tek yönetici onayı için şifrenizi doğrulayın.',
        );
        if (!verified || !mounted) return;
        try {
          await _viewModel.decideCorrection(id, approve: approve, note: note);
          if (mounted) SpToast.success(context, successMessage);
        } catch (retryError) {
          if (mounted) {
            SpToast.error(context, AppStrings.userErrorMessage(retryError));
          }
        }
        return;
      }
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    } catch (error) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        if (_viewModel.loading) {
          return const SpSkeletonList(rows: 3, rowHeight: 112);
        }
        if (_viewModel.error != null) {
          return SpErrorState(
            error: _viewModel.error,
            onRetry: _viewModel.load,
          );
        }

        final rows = _viewModel.filteredCorrections;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.xl,
              runSpacing: AppSpacing.md,
              children: [
                SpMetricValue(
                  label: 'Toplam Talep',
                  value: '${_viewModel.totalCount}',
                ),
                SpMetricValue(
                  label: 'Onay Bekleyen',
                  value: '${_viewModel.pendingCount}',
                  tone: _viewModel.pendingCount > 0
                      ? SpTone.warning
                      : SpTone.neutral,
                ),
                SpMetricValue(
                  label: 'Onaylanan',
                  value: '${_viewModel.approvedCount}',
                  tone: SpTone.success,
                ),
                SpMetricValue(
                  label: 'Reddedilen',
                  value: '${_viewModel.rejectedCount}',
                  tone: SpTone.danger,
                ),
              ],
            ),
            if (!widget.readOnly) ...[
              const SizedBox(height: AppSpacing.lg),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  testId(
                    'btn_new_accrual_correction',
                    FilledButton.icon(
                      key: const Key('btn_new_accrual_correction'),
                      onPressed: _openNewRequest,
                      icon: const Icon(Icons.add),
                      label: const Text('Yeni Düzeltme Talebi'),
                    ),
                  ),
                  if (widget.canBulkTariff)
                    testId(
                      'btn_bulk_tariff_correction',
                      OutlinedButton.icon(
                        key: const Key('btn_bulk_tariff_correction'),
                        onPressed: _openBulkTariff,
                        icon: const Icon(Icons.auto_fix_high_outlined),
                        label: const Text('Toplu Tarife Düzeltmesi'),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SpFilterChip(
                  id: 'corrections_filter_all',
                  label: 'Tümü',
                  selected: _viewModel.statusFilter == 'ALL',
                  onSelected: () => _viewModel.setStatusFilter('ALL'),
                ),
                SpFilterChip(
                  id: 'corrections_filter_pending',
                  label: 'Bekleyen',
                  selected: _viewModel.statusFilter == 'PENDING',
                  tone: SpTone.warning,
                  onSelected: () => _viewModel.setStatusFilter('PENDING'),
                ),
                SpFilterChip(
                  id: 'corrections_filter_approved',
                  label: 'Onaylanan',
                  selected: _viewModel.statusFilter == 'APPROVED',
                  tone: SpTone.success,
                  onSelected: () => _viewModel.setStatusFilter('APPROVED'),
                ),
                SpFilterChip(
                  id: 'corrections_filter_rejected',
                  label: 'Reddedilen',
                  selected: _viewModel.statusFilter == 'REJECTED',
                  tone: SpTone.danger,
                  onSelected: () => _viewModel.setStatusFilter('REJECTED'),
                ),
                testId(
                  'corrections_kind_filter_button',
                  OutlinedButton.icon(
                    key: const Key('corrections_kind_filter_button'),
                    onPressed: _pickKindFilter,
                    icon: const Icon(Icons.filter_list, size: 18),
                    label: Text(
                      _viewModel.kindFilter == null
                          ? 'Tür: Tümü'
                          : 'Tür: ${AccrualCorrectionKind.tryParse(_viewModel.kindFilter!)?.labelTr ?? _viewModel.kindFilter}',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (rows.isEmpty)
              const SpGuidanceCard(
                icon: Icons.rule_folder_outlined,
                title: 'Tahakkuk düzeltme kaydı yok',
                message:
                    'Hatalı tahakkuklar iptal edilerek yeniden düzenlenebilir, alacak '
                    'dekontu kesilebilir, sorumluluk devri yapılabilir veya kapalı dönemler '
                    'için toplu tarife düzeltmesi başlatılabilir.',
              )
            else
              for (final correction in rows)
                AccrualCorrectionCard(
                  correction: correction,
                  readOnly: widget.readOnly,
                  busy: _viewModel.decidingId == correction.id,
                  onApprove: () => _approve(correction),
                  onReject: () => _reject(correction),
                ),
          ],
        );
      },
    );
  }
}
