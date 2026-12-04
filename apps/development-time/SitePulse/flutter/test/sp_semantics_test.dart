import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';

void main() {
  testWidgets('buttonSemantics announces a tappable card as one expandable button',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: buttonSemantics(
            expanded: false,
            child: InkWell(
              onTap: () {},
              child: const Column(children: [Text('Başlık'), Text('Ayrıntı')]),
            ),
          ),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.byType(InkWell)),
      matchesSemantics(
        label: 'Başlık\nAyrıntı',
        isButton: true,
        hasExpandedState: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
      ),
    );
    semantics.dispose();
  });
}
