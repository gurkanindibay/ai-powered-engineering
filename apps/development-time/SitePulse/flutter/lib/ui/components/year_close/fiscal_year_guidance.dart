import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';

import '../../../testing/test_id.dart';
import 'finance_desk_link.dart';

/// Shown while the site has no fiscal year at all.
class NoFiscalYearCard extends StatelessWidget {
  const NoFiscalYearCard({super.key, required this.role});
  final UserRole role;

  @override
  Widget build(BuildContext context) => SpGuidanceCard(
    icon: Icons.event_outlined,
    title: 'Henüz mali yıl yok',
    message:
        'Mali yıl, ilk aidat dönemi oluşturulduğunda burada açık olarak '
        'görünür ve 31 Aralık tarihinde sona erer.',
    action: FinanceDeskLink.ledger(role: role),
  );
}

/// What must happen before a running [year] can be closed and locked.
class YearClosePrerequisitesCard extends StatelessWidget {
  const YearClosePrerequisitesCard({
    super.key,
    required this.year,
    required this.role,
  });
  final int year;
  final UserRole role;

  @override
  Widget build(BuildContext context) => testId(
    'fiscal_year_prerequisites',
    SpGuidanceCard(
      key: const Key('fiscal_year_prerequisites'),
      icon: Icons.checklist_outlined,
      title: '$year yıl sonu kapanışı ön koşulları',
      message:
          '1. 12 ayın tamamı kapatılmalı.\n'
          '2. Mali yıl 31 Aralık $year tarihinde sona ermeli.\n'
          '3. Kapanıştan sonra denetçi raporu imzalamalı.\n'
          '4. Genel kurul kararı Karar defterine kaydedilmeli.',
      action: FinanceDeskLink.ledger(role: role),
    ),
  );
}

/// Ties the year's statements to the numbered decisions of the decisions book.
class AssemblyReferenceNote extends StatelessWidget {
  const AssemblyReferenceNote({super.key, required this.role});
  final UserRole role;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Mali yıl sonuçları, KMK 35 hesap raporu ve yedek akçe genel kurulda '
        'numaralı bir karara bağlanır.',
      ),
      FinanceDeskLink.assembly(role: role),
    ],
  );
}
