import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/virtual_iban_card.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

void main() {
  // covers: SC-07-01-03
  testWidgets('a flat without a virtual IBAN shows no number and no copy button', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: VirtualIbanCard(unitDesc: 'A Blok D:1')),
      ),
    );

    expect(find.text('Sanal IBAN henüz tahsis edilmedi'), findsOneWidget);
    expect(find.byKey(const Key('btn_virtual_iban_copy')), findsNothing);
    expect(find.textContaining('TR'), findsNothing);
  });

  // covers: SC-07-01-91
  testWidgets('the whole IBAN is readable at 375px', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const iban = 'TR920020500300505777763500';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: VirtualIbanCard(iban: iban)),
      ),
    );

    final editable = tester.state<EditableTextState>(find.byType(EditableText));
    final box = editable.renderEditable;
    final glyphs = box.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: iban.length),
    );
    expect(glyphs, isNotEmpty);
    for (final glyph in glyphs) {
      expect(glyph.right, lessThanOrEqualTo(box.size.width + 0.5));
      expect(glyph.bottom, lessThanOrEqualTo(box.size.height + 0.5));
    }
  });
}
