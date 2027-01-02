import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';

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
    this.endDate,
  });
  final int year;
  final UserRole role;

  /// Last day of the fiscal year, `yyyy-MM-dd`.
  final String? endDate;

  @override
  Widget build(BuildContext context) {
    final end =
        DateTime.tryParse(endDate ?? '') ??
        DateTime(year, DateTime.december, 31);
    String day(DateTime date) =>
        '${date.day} ${periodKeyLabel(DateFormat('yyyy-MM').format(date))}';
    final opens = day(DateTime(end.year, end.month, end.day + 1));
    return testId(
      'fiscal_year_prerequisites',
      SpGuidanceCard(
        key: const Key('fiscal_year_prerequisites'),
        icon: Icons.checklist_outlined,
        title: '$year yıl sonu kapanışı ön koşulları',
        message:
            '1. İlk aidat döneminden itibaren yılın bütün ayları kapatılmalı; '
            'sistem öncesi aylar sayılmaz.\n'
            '2. Mali yıl ${day(end)} tarihinde sona ermeli.\n'
            '3. Kapanıştan sonra denetçi atanmışsa raporu imzalar.\n'
            '4. Genel kurul kararı Karar defterine kaydedilmeli.\n'
            'Yıl sonu kapanışını muhasebeci (atanmamışsa yönetici) $opens '
            'tarihinden itibaren bu sayfadaki "Yıl sonu kapanışını başlat" '
            'düğmesiyle yapar.',
        action: FinanceDeskLink.ledger(role: role),
      ),
    );
  }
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
