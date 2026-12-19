import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';

/// Opens a full-screen guidance page explaining why a collection case lacks
/// legal basis (`!evidenceReady`) and how to complete it. Returns `true` if
/// the user chooses to open the Karar Defteri tab.
Future<bool?> showEvidenceGuidancePage(
  BuildContext context,
  CaseItem collectionCase,
) {
  final debtorLabel = collectionCase.debtorType == 'TENANT' ? 'Kiracı' : 'Kat maliki';
  return AppFullscreenPage.push<bool>(
    context: context,
    builder: (ctx) => AppFullscreenPage(
      title: 'Hukuki Dayanak Rehberi',
      subtitle: '${collectionCase.unitLabel} · $debtorLabel',
      icon: Icon(Icons.gavel_outlined, color: SpTone.warning.accent(ctx)),
      actions: [
        testId(
          'evidence_open_assembly',
          FilledButton.icon(
            key: const Key('evidence_open_assembly'),
            icon: const Icon(Icons.menu_book_outlined),
            label: const Text('Karar defterini aç'),
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ),
      ],
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SpGuidanceCard(
            icon: Icons.info_outline,
            title: 'İcra ve delil dosyası için hukuki dayanak gerekli',
            message:
                'İcra takibi başlatılabilmesi ve delil dosyasının (PDF) oluşturulabilmesi için bu takip dosyasındaki tüm borç kalemlerinin yasal dayanağı tanımlı olmalıdır.',
            tone: SpTone.warning,
            prominent: true,
          ),
          SizedBox(height: AppSpacing.lg),
          _GuidanceItem(
            id: 'evidence_step_budget',
            title: '1. Aidat ve işletme giderleri',
            body:
                'Yönetim Kokpiti → İşletme Projesi üzerinden yıllık işletme projesini onaylayın ve varsa genel kurul karar numarasını bağlayın.',
          ),
          _GuidanceItem(
            id: 'evidence_step_capital',
            title: '2. Demirbaş ve yatırım giderleri',
            body:
                'Karar Defteri sekmesinde ilgili yatırım veya demirbaş harcamasına ait kat malikleri kurulu kararını kaydedin.',
          ),
          _GuidanceItem(
            id: 'evidence_step_heat',
            title: '3. Isınma gideri paylaşımları',
            body:
                'İlgili döneme ait ısınma gideri paylaşım hesaplamasının borç kalemine bağlı olduğundan emin olun.',
          ),
        ],
      ),
    ),
  );
}

class _GuidanceItem extends StatelessWidget {
  final String id;
  final String title;
  final String body;

  const _GuidanceItem({
    required this.id,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return testId(
      id,
      Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: SpFontSize.body,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              body,
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: SpFontSize.caption,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Expandable payment plan card showing installment schedule and four-eyes approval state.
class PaymentPlanCard extends StatefulWidget {
  final PlanItem plan;
  final SpTone statusTone;
  final SpTone Function(String status) installmentTone;

  const PaymentPlanCard({
    super.key,
    required this.plan,
    required this.statusTone,
    required this.installmentTone,
  });

  @override
  State<PaymentPlanCard> createState() => _PaymentPlanCardState();
}

class _PaymentPlanCardState extends State<PaymentPlanCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.plan;
    final debtorLabel = p.debtorType.isEmpty
        ? null
        : (p.debtorType == 'TENANT' ? 'Kiracı' : 'Kat maliki');
    final title = debtorLabel == null ? p.unitLabel : '${p.unitLabel} · $debtorLabel';
    final hasFourEyes = (p.createdBy?.isNotEmpty ?? false) &&
        (p.approvedBy?.isNotEmpty ?? false);
    final hasCreatorOnly = (p.createdBy?.isNotEmpty ?? false) &&
        !(p.approvedBy?.isNotEmpty ?? false);

    return testId(
      'plan_${p.id}',
      Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.card(context),
          borderRadius: BorderRadius.circular(AppRadius.control),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              borderRadius: BorderRadius.circular(AppRadius.control),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: AppColors.textPrimary(context),
                          fontSize: SpFontSize.body,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      formatTry(p.total),
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: SpFontSize.body,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    SpStatusBadge(label: p.statusLabel, tone: widget.statusTone),
                  ]),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${p.installments.length} taksit · ödenen ${formatTry(p.paid)}',
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: SpFontSize.caption,
                          ),
                        ),
                      ),
                      testId(
                        'plan_toggle_${p.id}',
                        TextButton.icon(
                          key: Key('plan_toggle_${p.id}'),
                          onPressed: () => setState(() => _expanded = !_expanded),
                          icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 18),
                          label: Text(_expanded ? 'Detayları gizle' : 'Detayları gör'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_expanded) ...[
              const Divider(height: AppSpacing.lg),
              testId(
                'plan_details_${p.id}',
                Column(
                  key: Key('plan_details_${p.id}'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (hasFourEyes) ...[
                          const SpStatusBadge(
                            label: 'Çift yönetici onayı tamamlandı',
                            tone: SpTone.success,
                            icon: Icons.verified_outlined,
                          ),
                          Text(
                            'Oluşturan: ${p.createdBy} · Onaylayan: ${p.approvedBy}',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: SpFontSize.caption,
                            ),
                          ),
                        ] else if (hasCreatorOnly) ...[
                          const SpStatusBadge(
                            label: 'İkinci yönetici onayı bekleniyor',
                            tone: SpTone.warning,
                            icon: Icons.hourglass_top_outlined,
                          ),
                          Text(
                            'Oluşturan: ${p.createdBy}',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: SpFontSize.caption,
                            ),
                          ),
                        ] else
                          Text(
                            'Onay durumu: İki yönetici (dört göz) onayı ile oluşturulur',
                            style: TextStyle(
                              color: AppColors.textSecondary(context),
                              fontSize: SpFontSize.caption,
                            ),
                          ),
                      ],
                    ),
                    if (p.openedOn != null ||
                        p.graceDays > 0 ||
                        p.requiredToDate != null ||
                        p.waivePenaltyOnCompletion ||
                        (p.note?.isNotEmpty ?? false)) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        [
                          if (p.openedOn != null)
                            'Açılış: ${DateFormat('dd.MM.yyyy').format(p.openedOn!)}',
                          if (p.graceDays > 0) 'Ek süre: ${p.graceDays} gün',
                          if (p.requiredToDate != null)
                            'Bugüne kadar gereken: ${formatTry(p.requiredToDate!)}',
                          if (p.waivePenaltyOnCompletion)
                            'Tamamlanınca gecikme tazminatı silinir',
                          if (p.note?.isNotEmpty ?? false) 'Not: ${p.note}',
                        ].join(' · '),
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                          fontSize: SpFontSize.caption,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Taksit takvimi',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: SpFontSize.caption,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    if (p.installments.isEmpty)
                      Text(
                        'Taksit planı satırı bulunamadı.',
                        style: TextStyle(
                          color: AppColors.textSecondary(context),
                          fontSize: SpFontSize.caption,
                        ),
                      )
                    else
                      for (final inst in p.installments)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${inst.seq}. Taksit · ${inst.dueDate == null ? '-' : DateFormat('dd.MM.yyyy').format(inst.dueDate!)}',
                                  style: TextStyle(
                                    color: AppColors.textPrimary(context),
                                    fontSize: SpFontSize.caption,
                                  ),
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    formatTry(inst.amount),
                                    style: TextStyle(
                                      color: AppColors.textPrimary(context),
                                      fontSize: SpFontSize.caption,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (inst.covered > Decimal.zero &&
                                      inst.covered < inst.amount)
                                    Text(
                                      'Ödenen: ${formatTry(inst.covered)}',
                                      style: TextStyle(
                                        color: AppColors.textSecondary(context),
                                        fontSize: SpFontSize.caption,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              SpStatusBadge(
                                label: inst.statusLabel,
                                tone: widget.installmentTone(inst.status),
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
