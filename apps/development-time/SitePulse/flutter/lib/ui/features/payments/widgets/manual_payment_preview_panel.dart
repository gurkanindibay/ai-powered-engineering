import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../../domain/logging/app_logger.dart';
import '../../../../testing/test_id.dart';
import '../../../components/tr_formats.dart';

// period-refusal: shown by payment_tracking_actions.dart

/// Shows the unit's open months and where the entered amount would go, as the
/// server would allocate it. Reloads when [signature] changes.
class ManualPaymentPreviewPanel extends StatefulWidget {
  const ManualPaymentPreviewPanel({
    super.key,
    required this.changes,
    required this.signature,
    required this.load,
    required this.onClosedMonth,
    required this.closedNotice,
    this.onExcess,
  });

  final Listenable changes;
  final String Function() signature;
  final Future<ManualPaymentPreviewDto?> Function() load;

  /// What to say before money settles these months, or null when all are open.
  final String? Function(Iterable<String> periods) closedNotice;

  /// The server refused the date as a closed month (RC-1).
  final VoidCallback onClosedMonth;

  /// The amount is above what the selected debts owe on the chosen date.
  final ValueChanged<Decimal>? onExcess;

  @override
  State<ManualPaymentPreviewPanel> createState() =>
      _ManualPaymentPreviewPanelState();
}

class _ManualPaymentPreviewPanelState extends State<ManualPaymentPreviewPanel> {
  Timer? _debounce;
  String? _requested;
  ManualPaymentPreviewDto? _preview;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_schedule);
    _schedule();
  }

  @override
  void didUpdateWidget(ManualPaymentPreviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.changes != widget.changes) {
      oldWidget.changes.removeListener(_schedule);
      widget.changes.addListener(_schedule);
    }
    _schedule();
  }

  void _schedule() {
    final signature = widget.signature();
    if (signature == _requested) return;
    _requested = signature;
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 400),
      () => _load(signature),
    );
  }

  Future<void> _load(String signature) async {
    ManualPaymentPreviewDto? preview;
    String? error;
    try {
      preview = await widget.load();
    } on ApiException catch (e) {
      if (e.statusCode == 409 &&
          (PeriodRefusalCatalogue.parseCode(e.code) ??
                  PeriodRefusalCatalogue.parseCode(e.message)) ==
              PeriodRefusalCode.rc1) {
        if (mounted && signature == _requested) widget.onClosedMonth();
        return;
      }
      AppLogger.warn(
        'manual payment preview refused: ${e.statusCode}',
        tag: 'Payments',
      );
      error = 'Dağılım önizlemesi alınamadı.';
    } catch (e) {
      AppLogger.warn('manual payment preview failed', tag: 'Payments');
      error = 'Dağılım önizlemesi alınamadı.';
    }
    if (!mounted || signature != _requested) return;
    setState(() {
      _preview = preview;
      _error = error;
    });
    final excess = preview?.excess;
    if (excess != null && excess > Decimal.zero) widget.onExcess?.call(excess);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.changes.removeListener(_schedule);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(error),
      );
    }
    final preview = _preview;
    if (preview == null) return const SizedBox.shrink();
    // General collection names no month, so the allocation is what says
    // which closed months the cash settles (#1760).
    final notice = widget.closedNotice(
      preview.items
          .where((item) => item.applied > Decimal.zero)
          .map((item) => trMonthLabel(item.period)),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: testId(
        'payment_manual_preview',
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Açık borçlar ve tutarın dağılımı',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            if (preview.items.isEmpty) const Text('Açık borç yok.'),
            for (final item in preview.items)
              ListTile(
                dense: true,
                isThreeLine: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${item.period} · ${item.debtorType == 'TENANT' ? 'Kiracı' : 'Kat Maliki'}',
                ),
                subtitle: Text(
                  'Ödeme öncesi: ${formatTry(item.remaining + item.applied)}'
                  '${item.applied > Decimal.zero ? ' · Ödenecek: ${formatTry(item.applied)}' : ''}'
                  ' · Ödeme sonrası kalan: ${formatTry(item.remaining)}'
                  '${item.applied > Decimal.zero ? '\n${item.appliedPenalty > Decimal.zero ? 'Anapara ${formatTry(item.appliedPrincipal)} + gecikme ${formatTry(item.appliedPenalty)}' : 'Anapara ${formatTry(item.appliedPrincipal)}'}' : ''}',
                ),
                trailing: item.applied > Decimal.zero
                    ? Text(
                        formatTry(item.applied),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppColors.successText(context),
                        ),
                      )
                    : Text(
                        'Pay yok',
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                        ),
                      ),
              ),
            if ((preview.excess ?? Decimal.zero) > Decimal.zero)
              testId(
                'payment_manual_excess',
                Text(
                  'Girilen tutar, seçili borcun tahsilat tarihindeki bakiyesinden '
                  '${formatTry(preview.excess!)} fazla. Tutarı düşürün; diğer '
                  'borçlar için genel tahsilat kullanın.',
                  style: TextStyle(color: AppColors.dangerText(context)),
                ),
              ),
            if (preview.advance > Decimal.zero)
              Text('Avansa aktarılacak: ${formatTry(preview.advance)}'),
            if (notice != null)
              testId(
                'payment_manual_preview_closed_month',
                SpGuidanceCard(
                  key: const Key('payment_manual_preview_closed_month'),
                  icon: Icons.lock_outline,
                  tone: SpTone.warning,
                  title: 'Kapalı dönem',
                  message: notice,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
