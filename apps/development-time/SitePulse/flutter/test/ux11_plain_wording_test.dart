import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/auto_close_attention_card.dart';
import 'package:sitepulse/ui/features/dues_governance/widgets/accrual_correction_card.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

void main() {
  // covers: SC-07-11-24
  testWidgets('own pending correction offers Geri cek and names the approver', (
    tester,
  ) async {
    final correction = AccrualCorrection.fromJson({
      'id': 3,
      'unit_id': '25',
      'due_id': '127',
      'period': 'Kasım 2026',
      'kind': 'SPLIT_REISSUE',
      'amount': '200.00',
      'status': 'PENDING',
      'is_own_request': true,
      'caller_can_approve': false,
      'unit_label': 'A Blok D:4',
      'debtor_name': 'Ahmet Yılmaz',
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: AccrualCorrectionCard(correction: correction)),
      ),
    );

    expect(find.text('Günlere bölerek yeniden düzenle'), findsOneWidget);
    expect(find.text('Geri çek'), findsOneWidget);
    expect(
      find.textContaining('Onay: site yöneticisi veya bağımsız denetçi'),
      findsOneWidget,
    );
    expect(find.text('Reddet'), findsNothing);
  });

  // covers: SC-07-15-13
  testWidgets('auto-close card names the retry date and the reason', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AutoCloseAttentionCard(
            attention: AutoCloseAttention.reminderPending,
            period: DuesPeriodItem(
              id: '2',
              siteId: '1',
              periodName: 'Ekim 2026',
              dueDate: DateTime(2026, 10, 15),
              accountantCloses: true,
            ),
            check: null,
            closeInFlight: false,
            viewerIsAccountant: true,
            retryDate: '2026-11-22',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('3 günlük bekleme süresini tamamlamadı'),
      findsOneWidget,
    );
    expect(
      find.textContaining('22.11.2026 tarihinde yeniden denenecek'),
      findsOneWidget,
    );
  });
}
