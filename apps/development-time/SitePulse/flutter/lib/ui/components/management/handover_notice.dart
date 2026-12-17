import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';

class HandoverNotice extends StatelessWidget {
  const HandoverNotice({super.key, required this.overview});

  final ManagementOverview overview;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today =
        DateTime.tryParse(overview.siteToday ?? '') ??
        DateTime(now.year, now.month, now.day);
    final hasIncoming = overview.terms.any((term) {
      final start = DateTime.tryParse(term.startsOn);
      return term.isManager &&
          term.endsBefore == null &&
          start != null &&
          !start.isAfter(today);
    });
    if (!hasIncoming) return const SizedBox.shrink();
    final ends =
        overview.terms
            .where((term) => term.isManager)
            .map((term) {
              final start = DateTime.tryParse(term.startsOn);
              final end = DateTime.tryParse(term.endsBefore ?? '');
              return start != null &&
                      !start.isAfter(today) &&
                      end != null &&
                      end.isAfter(today)
                  ? end
                  : null;
            })
            .whereType<DateTime>()
            .toList()
          ..sort();
    if (ends.isEmpty) return const SizedBox.shrink();
    final end = ends.last;
    final date =
        '${end.day.toString().padLeft(2, '0')}.${end.month.toString().padLeft(2, '0')}.${end.year}';
    return SpGuidanceCard(
      icon: Icons.info_outline,
      title: 'Geçici devir süreci',
      message: 'Önceki yöneticinin erişimi $date tarihinde sona erer.',
      tone: SpTone.warning,
    );
  }
}
