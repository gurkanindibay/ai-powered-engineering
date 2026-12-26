import 'package:flutter/material.dart';

import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_skeleton.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/opening_balance_models.dart';
import 'package:sitepulse_domain/domain/repositories/opening_balance_repository.dart';

import '../../../../testing/test_id.dart';
import '../view_models/opening_balances_controller.dart';
import '../widgets/opening_money_step.dart';
import '../widgets/opening_summary.dart';
import '../widgets/opening_units_step.dart';
import 'opening_correction_page.dart';

/// The site's opening balances (SPEC-010 §4): a four-step entry for the manager,
/// read-only once confirmed and for the auditor and accountant.
class OpeningBalancesPage extends StatefulWidget {
  const OpeningBalancesPage({
    super.key,
    this.repository,
    this.canManage = false,
    this.today,
  });

  final OpeningBalanceRepository? repository;
  final bool canManage;
  final DateTime? today;

  static Future<void> open(BuildContext context, {required bool canManage}) =>
      AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => OpeningBalancesPage(canManage: canManage),
      );

  @override
  State<OpeningBalancesPage> createState() => _OpeningBalancesPageState();
}

class _OpeningBalancesPageState extends State<OpeningBalancesPage> {
  late final OpeningBalancesController _controller;
  final _moneyForm = GlobalKey<FormState>();
  int _step = 0;

  static const _stepTitles = [
    'Açılış tarihi',
    'Kasa, banka ve borçlar',
    'Daire borç ve alacakları',
    'Kontrol ve onay',
  ];

  @override
  void initState() {
    super.initState();
    _controller = OpeningBalancesController(
      widget.repository ?? RepositoryRegistry.openingBalancesOrNull()!,
      today: widget.today ?? DateTime.now(),
    )..load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _editing =>
      widget.canManage &&
      _controller.data != null &&
      !_controller.data!.confirmed;

  void _fail() {
    if (mounted) SpToast.error(context, _controller.error ?? '');
  }

  Future<void> _next() async {
    if (_step == 0 && _controller.openingDate == null) {
      SpToast.warning(context, 'Açılış tarihini seçin.');
      return;
    }
    if (_step == 1 && !(_moneyForm.currentState?.validate() ?? false)) return;
    // Saving here lets the server refuse a wrong line before the review.
    if (_step == 2) {
      if (_warnLateDebts()) return;
      if (!await _controller.save()) return _fail();
    }
    if (mounted) setState(() => _step++);
  }

  /// Warns and returns true when a line no longer fits the opening date.
  bool _warnLateDebts() {
    final hint = _controller.lateDebtHint;
    if (hint != null) SpToast.warning(context, hint);
    return hint != null;
  }

  Future<void> _saveDraft() async {
    if (_step == 1 && !(_moneyForm.currentState?.validate() ?? false)) return;
    if (_warnLateDebts()) return;
    if (!await _controller.save()) return _fail();
    if (mounted) SpToast.success(context, 'Taslak kaydedildi.');
  }

  Future<void> _addCorrection() => AppFullscreenPage.push<void>(
    context: context,
    builder: (_) => OpeningCorrectionPage(controller: _controller),
  );

  Future<void> _confirm() async {
    final accepted = await AppFullscreenPage.pushConfirmation(
      context: context,
      title: 'Açılış bakiyeleri onaylansın mı?',
      message:
          'Onaylanan kayıtlar düzenlenemez veya silinemez; yalnızca gerekçeli '
          'düzeltme eklenebilir. Tutarları kontrol ederek onaylayın.',
      confirmId: 'opening_confirm_accept',
      cancelId: 'opening_confirm_cancel',
    );
    if (accepted != true) return;
    if (!await _controller.confirm()) return _fail();
    if (mounted) SpToast.success(context, 'Açılış bakiyeleri onaylandı.');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) => AppFullscreenPage(
      title: 'Açılış bakiyeleri',
      subtitle: _editing ? 'Adım ${_step + 1}/4 · ${_stepTitles[_step]}' : null,
      bottomBar: _editing ? _bar(context) : null,
      child: _body(context),
    ),
  );

  Widget _body(BuildContext context) {
    final data = _controller.data;
    if (data == null) {
      if (_controller.busy) return const SpSkeletonList(rows: 4);
      return SpGuidanceCard(
        icon: Icons.cloud_off_outlined,
        tone: SpTone.danger,
        title: 'Açılış bakiyeleri yüklenemedi',
        message: _controller.error ?? '',
        action: testId(
          'opening_retry',
          OutlinedButton(
            key: const Key('opening_retry'),
            onPressed: _controller.load,
            child: const Text('Tekrar dene'),
          ),
        ),
      );
    }
    if (!_editing) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OpeningSummary(data: data),
          if (widget.canManage && data.confirmed) ...[
            const SizedBox(height: AppSpacing.lg),
            testId(
              'opening_add_correction',
              FilledButton.icon(
                key: const Key('opening_add_correction'),
                icon: const Icon(Icons.edit_note_outlined),
                label: const Text('Düzeltme ekle'),
                onPressed: _controller.busy ? null : _addCorrection,
              ),
            ),
          ],
        ],
      );
    }
    return switch (_step) {
      0 => OpeningDateStep(controller: _controller),
      1 => OpeningMoneyStep(formKey: _moneyForm, controller: _controller),
      2 => OpeningUnitsStep(controller: _controller),
      _ => OpeningSummary(
        data: OpeningBalances(
          draft: _controller.draft,
          fiscalYearStartMonth: data.fiscalYearStartMonth,
          units: data.units,
        ),
        reviewing: true,
      ),
    };
  }

  Widget _bar(BuildContext context) {
    final busy = _controller.busy;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        testId(
          'opening_save_draft',
          TextButton(
            key: const Key('opening_save_draft'),
            onPressed: busy || _controller.openingDate == null
                ? null
                : _saveDraft,
            child: const Text('Taslağı kaydet'),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            if (_step > 0) ...[
              Expanded(
                child: testId(
                  'opening_back',
                  OutlinedButton(
                    key: const Key('opening_back'),
                    onPressed: busy ? null : () => setState(() => _step--),
                    child: const Text('Geri'),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
            ],
            Expanded(
              child: _step < 3
                  ? testId(
                      'opening_next',
                      FilledButton(
                        key: const Key('opening_next'),
                        onPressed: busy ? null : _next,
                        child: const Text('İleri'),
                      ),
                    )
                  : testId(
                      'opening_confirm',
                      FilledButton(
                        key: const Key('opening_confirm'),
                        onPressed: busy ? null : _confirm,
                        child: const Text('Onayla'),
                      ),
                    ),
            ),
          ],
        ),
      ],
    );
  }
}
