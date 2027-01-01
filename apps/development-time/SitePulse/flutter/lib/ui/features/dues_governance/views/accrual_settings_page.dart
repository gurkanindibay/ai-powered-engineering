import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/testing/test_id.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/design_system/sp_error_state.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_skeleton.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/accrual_schedule.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_settings_repository.dart';

import '../view_models/accrual_settings_view_model.dart';

/// Manager settings screen for occupancy proration policy (`STORY-07-09`) and
/// recurring monthly accrual schedule (`STORY-07-10`).
class AccrualSettingsPage extends StatefulWidget {
  final String? siteId;
  final String siteName;
  final AccrualSettingsRepository? repository;
  final AccrualSettingsViewModel? viewModel;

  const AccrualSettingsPage({
    super.key,
    required this.siteId,
    required this.siteName,
    this.repository,
    this.viewModel,
  });

  @override
  State<AccrualSettingsPage> createState() => _AccrualSettingsPageState();
}

class _AccrualSettingsPageState extends State<AccrualSettingsPage> {
  late final AccrualSettingsViewModel _viewModel;
  late final bool _ownsViewModel;

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel =
        widget.viewModel ??
        AccrualSettingsViewModel(
          repository: widget.repository ?? RepositoryRegistry.accrualSettings(),
          siteId: widget.siteId,
        );
    Future.microtask(_viewModel.load);
  }

  @override
  void dispose() {
    if (_ownsViewModel) _viewModel.dispose();
    super.dispose();
  }

  Future<void> _toggleProration(bool enabled) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await _viewModel.setProrationEnabled(enabled);
      SpToast.showOn(
        messenger,
        result
            ? 'İşgal süresine göre aidat paylaştırma açıldı.'
            : 'İşgal süresine göre aidat paylaştırma kapatıldı.',
        ToastKind.success,
      );
    } catch (error) {
      SpToast.showOn(
        messenger,
        AppStrings.userErrorMessage(error),
        ToastKind.error,
      );
    }
  }

  Future<void> _saveSchedule() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _viewModel.saveSchedule();
      SpToast.showOn(
        messenger,
        'Tahakkuk takvimi kaydedildi.',
        ToastKind.success,
      );
    } catch (error) {
      SpToast.showOn(
        messenger,
        AppStrings.userErrorMessage(error),
        ToastKind.error,
      );
    }
  }

  Future<void> _pickAccrualDay() async {
    final current = _viewModel.draftSchedule;
    final day = await showSpSelection<int>(
      context: context,
      title: 'Aylık Tahakkuk Günü',
      options: List.generate(AccrualSchedule.maxAccrualDay, (i) => i + 1),
      labelOf: (v) => 'Her ayın $v. günü',
      selected: current.accrualDay,
      idOf: (v) => 'accrual_day_option_$v',
    );
    if (day != null) {
      _viewModel.updateDraft(current.copyWith(accrualDay: day));
    }
  }

  Future<void> _pickDueDay() async {
    final current = _viewModel.draftSchedule;
    final day = await showSpSelection<int>(
      context: context,
      title: 'Son Ödeme (Vade) Günü',
      options: List.generate(AccrualSchedule.maxDueDay, (i) => i + 1),
      labelOf: (v) => 'Her ayın $v. günü',
      selected: current.dueDay,
      idOf: (v) => 'due_day_option_$v',
    );
    if (day != null) {
      _viewModel.updateDraft(current.copyWith(dueDay: day));
    }
  }

  Future<void> _pickGraceDays() async {
    final current = _viewModel.draftSchedule;
    final days = await showSpSelection<int>(
      context: context,
      title: 'Gecikme Tazminatı Ek Süresi',
      options: List.generate(AccrualSchedule.maxGraceDays + 1, (i) => i),
      labelOf: (v) => v == 0 ? '0 gün (ek süre yok)' : '$v gün',
      selected: current.graceDays,
      idOf: (v) => 'grace_days_option_$v',
    );
    if (days != null) {
      _viewModel.updateDraft(current.copyWith(graceDays: days));
    }
  }

  Future<void> _pickCatchUpMonths() async {
    final current = _viewModel.draftSchedule;
    final months = await showSpSelection<int>(
      context: context,
      title: 'Geriye Dönük Telafi Sınırı',
      options: List.generate(AccrualSchedule.maxCatchUpMonths, (i) => i + 1),
      labelOf: (v) => '$v ay',
      selected: current.catchUpLimitMonths,
      idOf: (v) => 'catch_up_months_option_$v',
    );
    if (months != null) {
      _viewModel.updateDraft(current.copyWith(catchUpLimitMonths: months));
    }
  }

  Future<void> _pickGoLiveDate() async {
    final current = _viewModel.draftSchedule;
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current.goLiveDate ?? DateTime(now.year, now.month, 1),
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year + 2, 12, 31),
    );
    if (picked != null) {
      _viewModel.updateDraft(current.copyWith(goLiveDate: () => picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        return AppFullscreenPage(
          title: 'Tahakkuk ve Paylaştırma Ayarları',
          subtitle: widget.siteName,
          icon: Icon(
            Icons.tune_outlined,
            color: SpTone.info.accent(context),
          ),
          actions: [
            testId(
              'btn_accrual_settings_refresh',
              IconButton(
                key: const Key('btn_accrual_settings_refresh'),
                tooltip: 'Yenile',
                onPressed: _viewModel.loading ? null : _viewModel.load,
                icon: const Icon(Icons.refresh),
              ),
            ),
          ],
          child: _buildBody(context),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_viewModel.loading) {
      return const SpSkeletonList(rows: 3, rowHeight: 96);
    }
    if (_viewModel.error != null) {
      return SpErrorState(
        error: _viewModel.error,
        onRetry: _viewModel.load,
      );
    }

    final draft = _viewModel.draftSchedule;
    final textTheme = Theme.of(context).textTheme;
    final goLiveText = draft.goLiveDate == null
        ? 'Tanımlı değil (yalnızca cari dönem)'
        : DateFormat('dd.MM.yyyy').format(draft.goLiveDate!);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        testId(
          'proration_policy_card',
          Card(
            key: const Key('proration_policy_card'),
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Günlük Paylaştırma Politikası',
                          style: textTheme.titleMedium,
                        ),
                      ),
                      testId(
                        'proration_policy_badge',
                        SpStatusBadge(
                          label: _viewModel.prorationEnabled ? 'Açık' : 'Kapalı',
                          tone: _viewModel.prorationEnabled
                              ? SpTone.success
                              : SpTone.neutral,
                          icon: _viewModel.prorationEnabled
                              ? Icons.check_circle_outline
                              : Icons.pause_circle_outline,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  testId(
                    'proration_policy_switch',
                    SwitchListTile.adaptive(
                      key: const Key('proration_policy_switch'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('İşgal süresine göre aidat paylaştır'),
                      subtitle: const Text(
                        'Varsayılan kapalıdır. Açık olduğunda taşınma ve mülkiyet devri '
                        'tarihlerine göre ay içi gün hesabı yapılır; yalnızca yönetim planınız '
                        'izin veriyorsa açın.',
                      ),
                      value: _viewModel.prorationEnabled,
                      onChanged: _viewModel.savingProration
                          ? null
                          : _toggleProration,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        testId(
          'accrual_schedule_card',
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Düzenli Tahakkuk Takvimi',
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Değişiklikler bundan sonra tahakkuk edecek dönemlere uygulanır; '
                    'önceden oluşan borçların vade ve ek süreleri korunur.',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary(context),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _ScheduleSettingRow(
                    id: 'accrual_schedule_accrual_day',
                    label: 'Tahakkuk günü',
                    value: 'Her ayın ${draft.accrualDay}. günü',
                    helper: 'Zamanlayıcı bu gün veya sonrasında aylık borcu oluşturur (1–28).',
                    onTap: _viewModel.savingSchedule ? null : _pickAccrualDay,
                  ),
                  const Divider(height: AppSpacing.lg),
                  _ScheduleSettingRow(
                    id: 'accrual_schedule_due_day',
                    label: 'Son ödeme günü',
                    value: 'Her ayın ${draft.dueDay}. günü',
                    helper: 'Kısa aylarda ayın son günü vade kabul edilir (1–31).',
                    onTap: _viewModel.savingSchedule ? null : _pickDueDay,
                  ),
                  const Divider(height: AppSpacing.lg),
                  _ScheduleSettingRow(
                    id: 'accrual_schedule_grace_days',
                    label: 'Gecikme ek süresi',
                    value: draft.graceDays == 0
                        ? '0 gün (yok)'
                        : '${draft.graceDays} gün',
                    helper: 'Vade sonrası gecikme tazminatı başlamadan tanınan süre (0–30 gün).',
                    onTap: _viewModel.savingSchedule ? null : _pickGraceDays,
                  ),
                  const Divider(height: AppSpacing.lg),
                  _ScheduleSettingRow(
                    id: 'accrual_schedule_catch_up_months',
                    label: 'Geriye dönük telafi sınırı',
                    value: '${draft.catchUpLimitMonths} ay',
                    helper: 'Eksik kalmış en fazla bu kadar geçmiş dönem otomatik telafi edilir (1–60 ay).',
                    onTap: _viewModel.savingSchedule
                        ? null
                        : _pickCatchUpMonths,
                  ),
                  const Divider(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: _ScheduleSettingRow(
                          id: 'accrual_schedule_go_live_date',
                          label: 'Başlangıç (go-live) tarihi',
                          value: goLiveText,
                          helper: 'İlk dönemi olmayan sitelerde telafinin başlayacağı tarih.',
                          onTap: _viewModel.savingSchedule
                              ? null
                              : _pickGoLiveDate,
                        ),
                      ),
                      if (draft.goLiveDate != null)
                        testId(
                          'accrual_schedule_clear_go_live',
                          TextButton(
                            key: const Key('accrual_schedule_clear_go_live'),
                            onPressed: _viewModel.savingSchedule
                                ? null
                                : () => _viewModel.updateDraft(
                                    draft.copyWith(goLiveDate: () => null),
                                  ),
                            child: const Text('Temizle'),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      testId(
                        'accrual_schedule_save',
                        FilledButton.icon(
                          key: const Key('accrual_schedule_save'),
                          onPressed:
                              _viewModel.savingSchedule ||
                                  !_viewModel.hasScheduleChanges
                              ? null
                              : _saveSchedule,
                          icon: const Icon(Icons.save_outlined),
                          label: Text(
                            _viewModel.savingSchedule
                                ? 'Kaydediliyor...'
                                : 'Takvimi Kaydet',
                          ),
                        ),
                      ),
                      if (_viewModel.hasScheduleChanges)
                        testId(
                          'accrual_schedule_reset',
                          OutlinedButton(
                            key: const Key('accrual_schedule_reset'),
                            onPressed: _viewModel.savingSchedule
                                ? null
                                : _viewModel.resetDraft,
                            child: const Text('Değişiklikleri Geri Al'),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const SpGuidanceCard(
          icon: Icons.info_outline,
          title: 'Tahakkuk ve Paylaştırma Notu',
          message:
              'Dönem kapatma ve çalışma modu (Basit/Standart) ayarları Aidat Dönemleri '
              'ekranından yönetilir. Burada yapılan tahakkuk günü ve vade değişiklikleri '
              'yalnızca gelecek tahakkuklara yansır.',
        ),
      ],
    );
  }
}

class _ScheduleSettingRow extends StatelessWidget {
  final String id;
  final String label;
  final String value;
  final String helper;
  final VoidCallback? onTap;

  const _ScheduleSettingRow({
    required this.id,
    required this.label,
    required this.value,
    required this.helper,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return buttonSemantics(
      child: testId(
        id,
        InkWell(
          key: Key(id),
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.control),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: LayoutBuilder(builder: (context, constraints) {
              // Narrow rows put the value under the description.
              final narrow = constraints.maxWidth < AppBreakpoints.phone;
              final valueText = Text(
                value,
                style: textTheme.titleSmall?.copyWith(
                  color: SpTone.info.foreground(context),
                ),
              );
              return Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: textTheme.bodyMedium),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          helper,
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                        if (narrow) ...[
                          const SizedBox(height: AppSpacing.xs),
                          valueText,
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  if (!narrow) ...[
                    valueText,
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  Icon(
                    Icons.chevron_right,
                    color: AppColors.textSecondary(context),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}
