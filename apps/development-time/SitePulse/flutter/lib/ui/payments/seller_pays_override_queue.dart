import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse/l10n/app_strings.dart';

import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse/repository_registry.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../components/audit_labels.dart';

/// Four-eyes approval queue for "seller pays the remaining capital installments" requests.
/// A request changes who is billed only after a different manager approves it.
class SellerPaysOverrideQueuePage extends StatefulWidget {
  /// Replaces the API list call in tests.
  final Future<List<SellerPaysOverrideItem>> Function()? loader;

  /// Replaces the API decision call in tests.
  final Future<void> Function(int id, {required bool approve, String? note})? decider;
  final PaymentsPhase3Repository? repository;

  const SellerPaysOverrideQueuePage({
    super.key,
    this.loader,
    this.decider,
    this.repository,
  });

  static Future<void> open(BuildContext context) => AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => const SellerPaysOverrideQueuePage(),
      );

  @override
  State<SellerPaysOverrideQueuePage> createState() => _SellerPaysOverrideQueuePageState();
}

class _SellerPaysOverrideQueuePageState extends State<SellerPaysOverrideQueuePage> {
  late Future<List<SellerPaysOverrideItem>> _requests;
  final _noteController = TextEditingController();
  int? _workingId;

  @override
  void initState() {
    super.initState();
    _requests = _load();
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  PaymentsPhase3Repository get _repo =>
      widget.repository ?? RepositoryRegistry.paymentsPhase3();

  Future<List<SellerPaysOverrideItem>> _load() =>
      (widget.loader ?? _repo.sellerPaysOverrides)();

  void _reload() => setState(() => _requests = _load());

  Future<void> _decide(SellerPaysOverrideItem item, {required bool approve}) async {
    final total = item.installmentsTotal;
    final confirmed = await showSpConfirmDialog(
      context,
      title: approve ? 'Talep onaylansın mı?' : 'Talep reddedilsin mi?',
      message: '${_flat(item)} · Satıcı: ${item.sellerName} · Alıcı: ${item.buyerName}\n'
          '${approve ? 'Kalan demirbaş taksitleri${total == null ? '' : ' (${formatTry(total)})'} satıcıya yazılacak.' : 'Kalan demirbaş taksitleri alıcıya yazılacak.'}',
      confirmLabel: approve ? 'Onayla' : 'Reddet',
      confirmKey: 'seller_pays_confirm',
      destructive: !approve,
    );
    if (!confirmed || !mounted) return;
    setState(() => _workingId = item.id);
    final note = _noteController.text.trim();
    try {
      await (widget.decider ?? _repo.decideSellerPaysOverride)(
        item.id,
        approve: approve,
        note: note.isEmpty ? null : note,
      );
      if (!mounted) return;
      SpToast.success(
        context,
        approve ? 'Satıcı öder talebi onaylandı.' : 'Satıcı öder talebi reddedildi.',
      );
      _noteController.clear();
      _reload();
    } catch (error) {
      // The API message names the four-eyes rule when the requester approves their own request.
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _workingId = null);
    }
  }

  static final _day = DateFormat('dd.MM.yyyy');

  static String _flat(SellerPaysOverrideItem item) =>
      item.unitLabel.isEmpty ? 'Daire ${item.unitId}' : item.unitLabel;

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
        title: 'Satıcı öder talepleri',
        subtitle: 'Kalan demirbaş taksitlerini satıcıya yazmak için dört göz onayı',
        icon: const Icon(Icons.swap_horiz, color: AppColors.accentCyan),
        isScrollable: false,
        child: FutureBuilder<List<SellerPaysOverrideItem>>(
          future: _requests,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return SpGuidanceCard(
                icon: Icons.error_outline,
                title: 'Talepler yüklenemedi',
                message: AppStrings.userErrorMessage(snapshot.error),
                tone: SpTone.danger,
              );
            }
            final all = snapshot.data ?? const <SellerPaysOverrideItem>[];
            final pending = all.where((item) => item.status == 'PENDING').toList();
            final decided = all.where((item) => item.status != 'PENDING').toList();
            if (all.isEmpty) {
              return const SpGuidanceCard(
                icon: Icons.check_circle_outline,
                title: 'Bekleyen satıcı öder talebi yok',
                message: 'Tapu devrinde istenen talepler burada onay bekler.',
                tone: SpTone.neutral,
              );
            }
            return ListView(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              children: [
                testId('seller_pays_decision_note', TextFormField(
                  textInputAction: TextInputAction.done,
                  key: const Key('seller_pays_decision_note'),
                  controller: _noteController,
                  decoration: const InputDecoration(
                    labelText: 'Karar notu (isteğe bağlı)',
                    border: OutlineInputBorder(),
                  ),
                )),
                const SizedBox(height: AppSpacing.md),
                if (pending.isEmpty) const Text('Bekleyen satıcı öder talebi yok'),
                for (final item in pending) _card(context, item),
                if (decided.isNotEmpty)
                  Text('Karar geçmişi', style: Theme.of(context).textTheme.titleSmall),
                for (final item in decided) _card(context, item),
              ],
            );
          },
        ),
      );

  Widget _card(BuildContext context, SellerPaysOverrideItem item) => testId(
        'seller_pays_override_${item.id}',
        Container(
          key: Key('seller_pays_override_${item.id}'),
          margin: const EdgeInsets.only(bottom: AppSpacing.md),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.card(context),
            borderRadius: BorderRadius.circular(AppRadius.control),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(_flat(item), style: Theme.of(context).textTheme.titleMedium),
                  ),
                  SpStatusBadge(
                    label: recordStatusLabel(item.status),
                    tone: switch (item.status) {
                      'APPROVED' => SpTone.success,
                      'REJECTED' => SpTone.danger,
                      _ => SpTone.warning,
                    },
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text('Satıcı: ${item.sellerName} · Alıcı: ${item.buyerName}'),
              if (item.transferDate != null) Text('Satış tarihi: ${_day.format(item.transferDate!)}'),
              for (final i in item.installments)
                Text('${i.projectTitle} · ${i.installmentNumber}. taksit · ${formatTry(i.amount)}'),
              if (item.installments.isNotEmpty && item.installmentsTotal != null)
                Text('Toplam: ${formatTry(item.installmentsTotal!)}', style: Theme.of(context).textTheme.titleSmall),
              Text('Gerekçe: ${item.reason}'),
              Text('Talep eden: ${accessActorLabel(item.requestedBy)}'),
              if (item.status != 'PENDING')
                Text([
                  if (item.decidedBy != null) 'Karar: ${accessActorLabel(item.decidedBy!)}',
                  if (item.decidedAt != null) _day.format(item.decidedAt!.toLocal()),
                  if ((item.decisionNote ?? '').isNotEmpty) item.decisionNote!,
                ].join(' · '))
              else if (!item.callerCanApprove)
                testId('seller_pays_own_request_${item.id}', Padding(
                  key: Key('seller_pays_own_request_${item.id}'),
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: const Text('Kendi talebiniz: onay veya ret için başka bir yönetici gerekir.'),
                ))
              else ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  testId('seller_pays_approve_${item.id}', ElevatedButton(
                    key: Key('seller_pays_approve_${item.id}'),
                    onPressed: _workingId == item.id ? null : () => _decide(item, approve: true),
                    child: const Text('Onayla'),
                  )),
                  testId('seller_pays_reject_${item.id}', OutlinedButton(
                    key: Key('seller_pays_reject_${item.id}'),
                    onPressed: _workingId == item.id ? null : () => _decide(item, approve: false),
                    child: const Text('Reddet'),
                  )),
                ],
              ),
              ],
            ],
          ),
        ),
      );
}
