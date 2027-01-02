import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/testing/test_id.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/design_system/sp_error_state.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_metric.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_skeleton.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'package:sitepulse/ui/components/year_close/year_close_labels.dart';

import '../view_models/accrual_corrections_view_model.dart';

/// Full-screen EC-6 workflow for requesting bulk tariff corrections on a closed
/// billing period (`POST /api/v1/billing-periods/{id}/bulk-tariff-correction`).
class BulkTariffCorrectionPage extends StatefulWidget {
  final AccrualCorrectionsViewModel viewModel;
  final String? initialPeriodId;

  const BulkTariffCorrectionPage({
    super.key,
    required this.viewModel,
    this.initialPeriodId,
  });

  @override
  State<BulkTariffCorrectionPage> createState() =>
      _BulkTariffCorrectionPageState();
}

class _BulkTariffCorrectionPageState extends State<BulkTariffCorrectionPage> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();

  bool _loading = true;
  bool _submitting = false;
  Object? _error;
  List<DuesPeriodItem> _closedPeriods = const [];
  List<HouseTypeTariff> _houseTypes = const [];
  DuesPeriodItem? _selectedPeriod;
  String? _selectedHouseType;
  BulkTariffCorrectionResult? _result;
  List<BulkTariffPreviewItem>? _preview;
  int _previewRequest = 0;

  @override
  void initState() {
    super.initState();
    _loadMetadata();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMetadata() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        widget.viewModel.loadClosedBillingPeriods(),
        widget.viewModel.loadHouseTypes(),
      ]);
      if (!mounted) return;
      final periods = results[0] as List<DuesPeriodItem>;
      final types = results[1] as List<HouseTypeTariff>;
      DuesPeriodItem? initial;
      if (widget.initialPeriodId != null) {
        for (final p in periods) {
          if (p.id == widget.initialPeriodId ||
              p.periodName == widget.initialPeriodId) {
            initial = p;
            break;
          }
        }
      }
      initial ??= periods.isNotEmpty ? periods.first : null;
      setState(() {
        _closedPeriods = periods;
        _houseTypes = types;
        _selectedPeriod = initial;
      });
      _refreshPreview();
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickPeriod() async {
    if (_closedPeriods.isEmpty) return;
    final chosen = await showSpSelection<DuesPeriodItem>(
      context: context,
      title: 'Kapalı Dönem Seçin',
      options: _closedPeriods,
      labelOf: (p) => '${p.periodName} (${monthStateLabel(p.status)})',
      selected: _selectedPeriod,
      idOf: (p) => 'bulk_tariff_period_${p.id}',
    );
    if (chosen == null) return;
    setState(() => _selectedPeriod = chosen);
    _refreshPreview();
  }

  Future<void> _pickHouseType() async {
    const allKey = '__ALL__';
    final options = [allKey, ..._houseTypes.map((t) => t.typeName)];
    final chosen = await showSpSelection<String>(
      context: context,
      title: 'Daire Tipi Filtresi',
      options: options,
      labelOf: (v) => v == allKey ? 'Tüm daire tipleri' : v,
      selected: _selectedHouseType ?? allKey,
      idOf: (v) => 'bulk_tariff_type_$v',
    );
    if (chosen == null) return;
    setState(() => _selectedHouseType = chosen == allKey ? null : chosen);
    _refreshPreview();
  }

  Future<void> _refreshPreview() async {
    final request = ++_previewRequest;
    final period = _selectedPeriod;
    final text = _amountCtrl.text.trim();
    final amount = text.isEmpty ? null : MoneyInput.parse(text).amount;
    setState(() => _preview = null);
    if (period == null || (text.isNotEmpty && amount == null)) return;
    try {
      final res = await widget.viewModel.previewBulkTariffCorrection(
        period.id,
        BulkTariffCorrectionInput(
          houseType: _selectedHouseType,
          newAmount: amount,
          reason: 'Önizleme',
          dryRun: true,
        ),
      );
      if (mounted && request == _previewRequest) {
        setState(() => _preview = res.preview);
      }
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Bulk tariff preview failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Widget _previewCard(List<BulkTariffPreviewItem> items) {
    var current = Decimal.zero;
    var next = Decimal.zero;
    var advance = Decimal.zero;
    for (final item in items) {
      current += item.currentAmount;
      next += item.newAmount;
      advance += item.advanceAmount;
    }
    return testId(
      'bulk_tariff_preview',
      SpGuidanceCard(
        key: const Key('bulk_tariff_preview'),
        icon: Icons.compare_arrows_outlined,
        title: 'Önizleme: ${items.length} borç etkilenecek',
        message: [
          'Toplam: ${formatTry(current)} → ${formatTry(next)} '
              '(net fark ${formatTry(next - current)})',
          'Avansa aktarılacak: ${formatTry(advance)}',
          for (final item in items)
            '${item.unitLabel}: ${formatTry(item.currentAmount)} → '
                '${formatTry(item.newAmount)}',
        ].join('\n'),
      ),
    );
  }

  Future<void> _submit() async {
    final period = _selectedPeriod;
    if (period == null || !_formKey.currentState!.validate()) return;

    final confirmed = await showSpConfirmDialog(
      context,
      title: 'Toplu Tarife Düzeltmesi Başlat',
      message:
          '${period.periodName} dönemi için uygun kapalı dönem borçlarına toplu '
          'düzeltme talebi oluşturulacaktır. Oluşan talepler dört göz onayına düşer.',
      confirmLabel: 'Talepleri Oluştur',
    );
    if (!confirmed || !mounted) return;

    final Decimal? amount = _amountCtrl.text.trim().isEmpty
        ? null
        : MoneyInput.parse(_amountCtrl.text).amount;

    setState(() => _submitting = true);
    try {
      final res = await widget.viewModel.requestBulkTariffCorrection(
        period.id,
        BulkTariffCorrectionInput(
          houseType: _selectedHouseType,
          newAmount: amount,
          reason: _reasonCtrl.text.trim(),
        ),
      );
      if (!mounted) return;
      setState(() => _result = res);
      SpToast.success(
        context,
        '${res.createdCount} düzeltme talebi oluşturuldu.',
      );
    } catch (error) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppFullscreenPage(
      title: 'Toplu Tarife Düzeltmesi',
      subtitle: 'Kapalı dönem borçları için açık ayda düzeltme talebi üretir',
      icon: Icon(
        Icons.auto_fix_high_outlined,
        color: SpTone.accent.accent(context),
      ),
      bottomBar: _closedPeriods.isEmpty
          ? null
          : AppFullscreenPage.buildBottomBar(
              context: context,
              children: [
                testId(
                  'btn_cancel_bulk_tariff',
                  OutlinedButton(
                    key: const Key('btn_cancel_bulk_tariff'),
                    onPressed: _submitting
                        ? null
                        : () => Navigator.pop(context),
                    child: const Text(AppStrings.cancel),
                  ),
                ),
                testId(
                  'btn_submit_bulk_tariff',
                  FilledButton.icon(
                    key: const Key('btn_submit_bulk_tariff'),
                    onPressed: _submitting || _selectedPeriod == null
                        ? null
                        : _submit,
                    icon: const Icon(Icons.playlist_add_check_outlined),
                    label: Text(
                      _submitting
                          ? 'Oluşturuluyor...'
                          : 'Toplu Düzeltme Başlat',
                    ),
                  ),
                ),
              ],
            ),
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const SpSkeletonList(rows: 3, rowHeight: 84);
    }
    if (_error != null) {
      return SpErrorState(error: _error, onRetry: _loadMetadata);
    }
    if (_closedPeriods.isEmpty) {
      return const SpGuidanceCard(
        icon: Icons.lock_clock_outlined,
        title: 'Kapalı dönem bulunamadı',
        message:
            'Toplu tarife düzeltmesi yalnızca kapalı veya kilitli aidat '
            'dönemleri için uygulanır ve karşılığı açık olan cari döneme işlenir.',
      );
    }

    final textTheme = Theme.of(context).textTheme;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          buttonSemantics(
            child: testId(
              'bulk_tariff_period_picker',
              InkWell(
                key: const Key('bulk_tariff_period_picker'),
                onTap: _submitting ? null : _pickPeriod,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Kapalı Aidat Dönemi',
                    suffixIcon: Icon(Icons.arrow_drop_down),
                  ),
                  child: Text(
                    _selectedPeriod == null
                        ? 'Dönem seçin'
                        : '${_selectedPeriod!.periodName} (${monthStateLabel(_selectedPeriod!.status)})',
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          buttonSemantics(
            child: testId(
              'bulk_tariff_house_type_picker',
              InkWell(
                key: const Key('bulk_tariff_house_type_picker'),
                onTap: _submitting ? null : _pickHouseType,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Daire Tipi (isteğe bağlı)',
                    suffixIcon: Icon(Icons.arrow_drop_down),
                  ),
                  child: Text(_selectedHouseType ?? 'Tüm daire tipleri'),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          testId(
            'bulk_tariff_amount_field',
            SpMoneyFormField(
              key: const Key('bulk_tariff_amount_field'),
              controller: _amountCtrl,
              required: false,
              enabled: !_submitting,
              onAmountChanged: (_) => _refreshPreview(),
              decoration: const InputDecoration(
                labelText: 'Hedef Tarife Tutarı (₺, isteğe bağlı)',
                helperText:
                    'Boş bırakılırsa her dairenin güncel daire tipi tarifesi esas alınır.',
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          testId(
            'bulk_tariff_reason_field',
            TextFormField(
              key: const Key('bulk_tariff_reason_field'),
              controller: _reasonCtrl,
              enabled: !_submitting,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Düzeltme Gerekçesi',
                hintText: 'En az 5 karakter (örn. Genel kurul sonrası tarife farkı)',
              ),
              validator: (v) => (v?.trim().length ?? 0) < 5
                  ? 'Gerekçe en az 5 karakter olmalıdır.'
                  : null,
            ),
          ),
          if (_preview case final preview?) ...[
            const SizedBox(height: AppSpacing.md),
            _previewCard(preview),
          ],
          const SizedBox(height: AppSpacing.md),
          const SpGuidanceCard(
            icon: Icons.rule_outlined,
            title: 'Onay ve Muhasebe Kuralı',
            message:
                'Her borç için talep dört göz onayına düşer. Orijinal borç kaydı '
                'silinmez; fazla ödenmiş tutar avans bakiyesine aktarılır ve ters '
                'kayıtlar deftere işlenir.',
          ),
          if (_result case final result?) ...[
            const SizedBox(height: AppSpacing.lg),
            testId(
              'bulk_tariff_result_card',
              Card(
                key: const Key('bulk_tariff_result_card'),
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${result.periodKey} · Toplu Düzeltme Özeti',
                        style: textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        spacing: AppSpacing.xl,
                        runSpacing: AppSpacing.md,
                        children: [
                          SpMetricValue(
                            label: 'Oluşturulan Talep',
                            value: '${result.createdCount}',
                            tone: SpTone.success,
                          ),
                          SpMetricValue(
                            label: 'Atlanan Borç',
                            value: '${result.skippedCount}',
                            tone: result.skippedCount > 0
                                ? SpTone.warning
                                : SpTone.neutral,
                          ),
                        ],
                      ),
                      if (result.skipped.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'Atlanan Kayıtlar',
                          style: textTheme.labelLarge,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        for (final skipped in result.skipped)
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                            child: Text(
                              '• ${skipped.unitLabel.trim().isEmpty ? 'Daire' : skipped.unitLabel.trim()}: ${skipped.reason}',
                              style: textTheme.bodySmall?.copyWith(
                                color: AppColors.textSecondary(context),
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
