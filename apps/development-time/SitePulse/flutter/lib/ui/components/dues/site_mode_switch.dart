import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../testing/test_id.dart';
import '../../design_system/sp_feedback.dart';
import 'billing_period_close_controller.dart';

/// The manager's switch between simple and standard mode (PM-1). It is absent
/// for anyone the server does not let switch.
class SiteModeSwitch extends StatefulWidget {
  const SiteModeSwitch({
    super.key,
    required this.controller,
    required this.onChanged,
    this.onStatus,
  });

  final BillingPeriodCloseController controller;

  /// Called after a switch, so defaults that follow the mode are read again.
  final VoidCallback onChanged;
  final ValueChanged<SiteModeStatus?>? onStatus;

  @override
  State<SiteModeSwitch> createState() => _SiteModeSwitchState();
}

class _SiteModeSwitchState extends State<SiteModeSwitch> {
  SiteModeStatus? _mode;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final mode = await widget.controller.loadSiteMode();
    if (!mounted) return;
    setState(() => _mode = mode);
    widget.onStatus?.call(mode);
  }

  Future<void> _switch(bool simple) async {
    final autoCloseWasOn = _mode?.autoCloseEnabled ?? false;
    setState(() => _saving = true);
    final mode = await widget.controller.switchSiteMode(simple: simple);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _mode = mode ?? _mode;
    });
    if (mode == null) {
      SpToast.error(context, 'Çalışma modu değiştirilemedi.');
      return;
    }
    if (autoCloseWasOn && !mode.autoCloseEnabled) {
      SpToast.warning(context, '"Önceki ayı otomatik kapat" kapatıldı.');
    }
    widget.onStatus?.call(mode);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final mode = _mode;
    if (mode == null || !mode.canSwitch) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          testId(
            'site_mode_selector',
            SegmentedButton<bool>(
              key: const Key('site_mode_selector'),
              segments: [
                ButtonSegment(
                  value: true,
                  label: testId('site_mode_simple', const Text('Basit mod')),
                ),
                ButtonSegment(
                  value: false,
                  label: testId(
                    'site_mode_standard',
                    const Text('Standart mod'),
                  ),
                ),
              ],
              selected: {mode.isSimple},
              onSelectionChanged: _saving
                  ? null
                  : (selected) => unawaited(_switch(selected.single)),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            mode.isSimple
                ? 'Basit modda otomatik kapanış varsayılan olarak açıktır. '
                      'Engel varsa dönem açık kalır.'
                : 'Standart modda dönemler kontrol listesiyle kapatılır. '
                      'Otomatik kapanışı aşağıdan açabilirsiniz.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
