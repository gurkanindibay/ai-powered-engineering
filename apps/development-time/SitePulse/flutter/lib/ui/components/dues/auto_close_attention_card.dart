import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tonal_button.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';

import '../../../testing/test_id.dart';
import '../tr_formats.dart';

class AutoCloseAttentionCard extends StatelessWidget {
  const AutoCloseAttentionCard({
    super.key,
    required this.attention,
    required this.period,
    required this.check,
    required this.closeInFlight,
    this.onReview,
    this.viewerIsAccountant = false,
    this.retryDate,
  });
  final AutoCloseAttention attention;
  final DuesPeriodItem period;
  final String? check;
  final bool closeInFlight;
  final VoidCallback? onReview;

  /// The accountant closes from the month card below, so no hand-off text.
  final bool viewerIsAccountant;

  /// ISO local date of the next automatic close retry, when one is scheduled.
  final String? retryDate;

  @override
  Widget build(BuildContext context) {
    final reason = switch (attention) {
      AutoCloseAttention.reminderPending =>
        retryDate == null
            ? 'Kapanış hatırlatması 3 günlük bekleme süresini tamamlamadı; '
                  'otomatik kapanış bekliyor. Beklemeden dönemi elle kapatabilirsiniz.'
            : 'Kapanış hatırlatması 3 günlük bekleme süresini tamamlamadı; '
                  'otomatik kapanış ${trDay(retryDate!)} tarihinde yeniden '
                  'denenecek. Beklemeden dönemi elle kapatabilirsiniz.',
      AutoCloseAttention.reopenedPeriod =>
        'Yeniden açıldı, düzeltmeden sonra elle kapatın.',
      AutoCloseAttention.earlierPeriodStillOpen =>
        'Daha eski bir dönem açık kaldı. Kapanışa en eski dönemden başlayın.',
      AutoCloseAttention.reviewChecks => check ?? 'Kapanış kontrolleri tamamlanmadığı için otomatik kapanış yapılmadı.',
    };
    final handOff = period.accountantCloses && !viewerIsAccountant;
    final message = handOff
        ? '$reason Dönemi atanmış muhasebeci kapatır.'
        : reason;
    return testId(
      'billing_period_auto_close_attention',
      SpGuidanceCard(
        icon: Icons.info_outline,
        title: 'Otomatik kapanış tamamlanmadı · ${period.periodName}',
        message: message,
        tone: SpTone.warning,
        action: period.accountantCloses || viewerIsAccountant
            ? null
            : SpTonalButton(
                id: 'billing_period_auto_close_review',
                label: 'Kapanış kontrollerini gör',
                icon: Icons.checklist,
                tone: SpTone.warning,
                onPressed: closeInFlight ? null : onReview,
              ),
      ),
    );
  }
}
