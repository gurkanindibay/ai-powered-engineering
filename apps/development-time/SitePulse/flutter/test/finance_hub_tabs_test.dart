import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/design_system/sp_filter_chip.dart';

void main() {
  testWidgets('when a chip is a section tab then it is announced as a tab', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Semantics(
            container: true,
            explicitChildNodes: true,
            role: SemanticsRole.tabBar,
            child: SpFilterChip(
              label: 'Defter',
              selected: true,
              onSelected: () {},
              tab: true,
            ),
          ),
        ),
      ),
    );

    final data = tester.getSemantics(find.bySemanticsLabel('Defter'));
    expect(data.role, SemanticsRole.tab);
    handle.dispose();
  });
}
