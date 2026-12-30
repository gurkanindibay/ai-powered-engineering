@Tags(['ui'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/announcement_composer_page.dart';
import 'package:sitepulse/ui/features/capital_projects/widgets/capital_projects_subtab_content.dart';
import 'package:sitepulse/ui/features/dues_governance/views/correction_impact.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

Future<void> _pumpPhone(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(375, 812);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: home));
}

bool _cut(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(find.text(text)).didExceedMaxLines;

void main() {
  test('a refused credit note or reissue amount has no effect preview', () {
    for (final kind in [
      AccrualCorrectionKind.creditNote,
      AccrualCorrectionKind.reissue,
    ]) {
      for (final amount in ['-5', '0', '0.001']) {
        expect(
          correctionImpactText(
            kind: kind,
            before: Decimal.fromInt(1500),
            entered: Decimal.parse(amount),
            sharesTotal: null,
          ),
          isNull,
          reason: '$kind $amount',
        );
      }
    }
  });

  testWidgets('the progress payment title is not cut on a phone', (
    tester,
  ) async {
    await _pumpPhone(
      tester,
      Scaffold(
        body: CapitalProjectsSubTabContent(
          activeSubTab: 2,
          project: CapitalProjectItem.fromJson(const {'id': '1'}),
          installments: const [],
          shares: const [],
          disbursements: const [],
          onAccrueInstallment: (_, _, _) async {},
          onRecordDisbursement: (_) {},
        ),
      ),
    );

    expect(_cut(tester, 'Müteahhit / Tedarikçi Hakediş Ödemeleri'), isFalse);
  });

  // covers: SC-02-05-09
  testWidgets('announcement required errors clear while editing', (
    tester,
  ) async {
    await _pumpPhone(
      tester,
      AnnouncementComposerPage(onSubmit: (_, _) async => true),
    );
    await tester.tap(find.text('Duyuruyu Yayınla'));
    await tester.pump();
    expect(find.text('Başlık zorunludur.'), findsOneWidget);
    expect(find.text('Duyuru metni zorunludur.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Bakım');
    await tester.enterText(find.byType(TextFormField).last, 'Yarın yapılacak.');
    await tester.pump();
    expect(find.text('Başlık zorunludur.'), findsNothing);
    expect(find.text('Duyuru metni zorunludur.'), findsNothing);
  });

  testWidgets('the announcement form subtitle is not cut on a phone', (
    tester,
  ) async {
    await _pumpPhone(
      tester,
      AnnouncementComposerPage(onSubmit: (_, _) async => true),
    );

    expect(
      _cut(tester, 'Duyuru, bu sitedeki sakinlerin ekranında gösterilir.'),
      isFalse,
    );
  });
}
