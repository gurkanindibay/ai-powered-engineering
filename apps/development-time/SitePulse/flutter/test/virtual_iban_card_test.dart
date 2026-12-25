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
}
