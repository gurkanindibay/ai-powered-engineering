import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../app_fullscreen_page.dart';
import '../tr_formats.dart';

/// Decided self-registration requests: who decided, when and why.
class RegistrationHistoryPage extends StatefulWidget {
  final Future<List<RegistrationDecisionItem>> Function() load;

  const RegistrationHistoryPage({super.key, required this.load});

  @override
  State<RegistrationHistoryPage> createState() =>
      _RegistrationHistoryPageState();
}

class _RegistrationHistoryPageState extends State<RegistrationHistoryPage> {
  late final Future<List<RegistrationDecisionItem>> _items = widget.load();

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Başvuru Geçmişi',
    child: FutureBuilder<List<RegistrationDecisionItem>>(
      future: _items,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return SpGuidanceCard(
            icon: Icons.error_outline,
            title: 'Geçmiş yüklenemedi',
            message: AppStrings.userErrorMessage(snapshot.error!),
            tone: SpTone.danger,
          );
        }
        final items = snapshot.data;
        if (items == null) {
          return const Center(
            child: CircularProgressIndicator(semanticsLabel: 'Yükleniyor'),
          );
        }
        if (items.isEmpty) {
          return const SpGuidanceCard(
            icon: Icons.history,
            title: 'Sonuçlanmış başvuru yok',
            message: 'Onaylanan veya reddedilen başvurular burada listelenir.',
            tone: SpTone.info,
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final item in items) _row(context, item)],
        );
      },
    ),
  );

  Widget _row(BuildContext context, RegistrationDecisionItem item) {
    final decided = item.decidedAt?.toLocal();
    final when = decided == null
        ? 'tarih kayıtlı değil'
        : trDay(decided.toIso8601String());
    final who = (item.decidedByName ?? '').trim().isEmpty
        ? 'karar veren kayıtlı değil'
        : item.decidedByName!;
    return testId(
      'registration_history_${item.id}',
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('${item.flatDesc} • ${item.fullName}'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${item.isResident ? 'Ev Sakini' : 'Kat Maliki'} • $when • $who',
            ),
            if (!item.approved)
              Text('Gerekçe: ${item.rejectionReason ?? 'belirtilmedi'}'),
            const SizedBox(height: AppSpacing.xs),
            SpStatusBadge(
              label: item.approved ? 'Onaylandı' : 'Reddedildi',
              tone: item.approved ? SpTone.success : SpTone.danger,
            ),
          ],
        ),
      ),
    );
  }
}
