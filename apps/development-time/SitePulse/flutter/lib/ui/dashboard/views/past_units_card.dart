import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/repositories/past_unit_repository.dart';

import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import '../../payments/resident_statement_page.dart';

/// Empty-state guidance shown when the resident has no active unit assigned.
class NoActiveUnitGuidanceCard extends StatelessWidget {
  const NoActiveUnitGuidanceCard({super.key});

  @override
  Widget build(BuildContext context) {
    return const SpGuidanceCard(
      icon: Icons.home_work_outlined,
      tone: SpTone.warning,
      prominent: true,
      tonedBorder: true,
      title: 'Tanımlı Daireniz Bulunmuyor',
      message:
          'SitePulse hesabınıza henüz bir daire kaydı atanmamıştır. Site yöneticinizden WhatsApp/SMS davet bağlantısı alarak veya bina yönetiminizle iletişime geçerek dairenizi tanımlatabilirsiniz.',
      tip:
          'Daireniz tanımlandığında adınıza tahakkuk eden aidatlar, Sanal IBAN ve hesap hareketleriniz burada listelenir.',
    );
  }
}

/// The flats a moved-out resident can still read their receipts and refunds of.
/// Shows nothing while there is no such flat.
class PastUnitsCard extends StatefulWidget {
  const PastUnitsCard({super.key, this.repository});

  final PastUnitRepository? repository;

  @override
  State<PastUnitsCard> createState() => _PastUnitsCardState();
}

class _PastUnitsCardState extends State<PastUnitsCard> {
  List<PastUnit> _units = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repository =
        widget.repository ?? RepositoryRegistry.pastUnitsOrNull();
    if (repository == null) return;
    try {
      final units = await repository.pastUnits();
      if (mounted) setState(() => _units = units);
    } catch (e, stack) {
      AppLogger.warn('Past units unavailable', error: e, stackTrace: stack);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_units.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Card(
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(
                'Geçmiş dairelerim',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final unit in _units)
              testId(
                'past_unit_${unit.unitId}',
                ListTile(
                  key: Key('past_unit_${unit.unitId}'),
                  leading: const Icon(Icons.history),
                  title: Text(unit.unitLabel),
                  subtitle: const Text('Makbuzlar ve iadeler'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => AppFullscreenPage.push<Object?>(
                    context: context,
                    builder: (_) => ResidentStatementPage(
                      unitId: unit.unitId,
                      subtitle: unit.unitLabel,
                      historyOnly: true,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
