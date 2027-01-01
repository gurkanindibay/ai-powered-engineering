import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse/ui/features/payments/views/payment_tracking_page.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

class _AgingTestController extends DashboardController {
  _AgingTestController(this._report) : super(startAuthenticated: true);

  final DebtAgingReportDto _report;

  @override
  bool get isDebtAgingLoading => false;

  @override
  String? get debtAgingError => null;

  @override
  DebtAgingReportDto? get debtAgingReport => _report;
}

void main() {
  // covers: SC-09-03-04, SC-02-04-13
  testWidgets(
    'DebtAgingWidget sizes aging boxes to content at desktop width and '
    'labels all-periods scope and principal + late fee totals',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final report = DebtAgingReportDto(
        asOfDate: DateTime(2026, 11, 19),
        totalCurrent: Decimal.parse('1000.00'),
        total1to30Days: Decimal.parse('3250.00'),
        total31to60Days: Decimal.parse('2000.00'),
        total60PlusDays: Decimal.parse('5000.00'),
        totalPenalty: Decimal.parse('496.25'),
        grandTotal: Decimal.parse('11746.25'),
        brackets: [
          DebtAgingBracketDto(
            unitId: 'u1',
            unitLabel: 'A-1',
            residentName: 'Ahmet Yılmaz',
            debtorType: 'OWNER',
            currentDue: Decimal.parse('1000.00'),
            overdue1to30Days: Decimal.parse('3250.00'),
            overdue31to60Days: Decimal.parse('2000.00'),
            overdue60PlusDays: Decimal.parse('5000.00'),
            accruedDelayPenalty: Decimal.parse('496.25'),
            totalOutstanding: Decimal.parse('11746.25'),
          ),
        ],
      );

      final controller = _AgingTestController(report);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: DebtAgingWidget(controller: controller, isEmbedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Period scope & principal-only labels
      expect(find.text('Borç Yaşlandırma (Tüm dönemler)'), findsOneWidget);
      expect(find.text('Tüm dönemler • Anapara'), findsOneWidget);
      expect(find.text('E-posta hatırlatması • Anapara'), findsOneWidget);
      expect(find.textContaining('SMS'), findsNothing);

      // Visible addition: principal (sum of 4 boxes) + penalty = grand total
      expect(find.text('Anapara (4 Kutu Toplamı)'), findsOneWidget);
      expect(find.text('₺11.250,00'), findsOneWidget);
      // covers: SC-09-03-10
      expect(find.text('Yasal gecikme tazminatı, aylık %5'), findsOneWidget);
      expect(find.textContaining('KMK %5'), findsNothing);
      expect(find.text('+₺496,25'), findsOneWidget);
      expect(find.text('Toplam Açık Alacak (Anapara + Zam)'), findsOneWidget);
      expect(find.text('₺11.746,25'), findsNWidgets(2));
      expect(find.text('Gecikme zammı dahil: ₺496,25'), findsOneWidget);

      // Aging boxes size to their content on desktop width (single row, compact height)
      final bucketTitles = [
        'Vadesi Gelmemiş',
        '1 - 30 Gün Gecikmiş',
        '31 - 60 Gün Gecikmiş',
        '60+ Gün (Yasal Takip)',
      ];
      final rects = [
        for (final title in bucketTitles)
          tester.getRect(
            find
                .ancestor(
                  of: find.text(title),
                  matching: find.byType(Container),
                )
                .first,
          ),
      ];
      for (final rect in rects) {
        expect(rect.top, equals(rects.first.top));
        expect(rect.height, lessThan(140));
      }

      // Per-unit list remains visible in the desktop viewport
      final unitRect = tester.getRect(find.text('A-1'));
      expect(unitRect.bottom, lessThanOrEqualTo(900));
    },
  );
}
