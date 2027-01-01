import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/unit_matching_criteria_card.dart';
import 'package:sitepulse/ui/components/virtual_iban_card.dart';
import 'package:sitepulse/ui/dashboard/dashboard_controller.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

DashboardController _controllerWithCriteria({
  required UserRole role,
  required String fullName,
  required List<String> payerNames,
}) {
  final controller = DashboardController(
    startAuthenticated: true,
    isTestMode: true,
  );
  controller.authSessionStore.userSession = UserSession(
    id: 'user-1',
    fullName: fullName,
    email: 'user@example.com',
    phone: '05550000000',
    role: role,
    siteName: 'Test Sitesi',
    unitName: 'A Blok D:14',
    authProvider: AuthProvider.local,
    permissions: const [],
  );
  controller.paymentsController.matchingCriteria = UnitMatchingCriteria(
    unitId: 'd-14',
    block: 'A Blok',
    unitNumber: 14,
    residentName: 'Malik Ayşe Yılmaz',
    virtualIban: 'TR120001001234567890123456',
    rememberedIbans: const [],
    registeredPayerNames: payerNames,
    recommendedDescription: 'A Blok D:14',
  );
  return controller;
}

void main() {
  // covers: SC-01-04-15
  testWidgets(
    'hiding the duplicate criteria IBAN leaves one labelled block with a copy label',
    (tester) async {
      final controller = _controllerWithCriteria(
        role: UserRole.homeOwner,
        fullName: 'Malik Ayşe Yılmaz',
        payerNames: const ['Malik Ayşe Yılmaz'],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const VirtualIbanCard(
                    iban: 'TR120001001234567890123456',
                    unitDesc: 'A Blok D:14',
                  ),
                  UnitMatchingCriteriaCard(
                    controller: controller,
                    showVirtualIban: false,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('TR120001001234567890123456'), findsOneWidget);
      expect(find.text('Daireye Özel Sanal IBAN'), findsOneWidget);
      expect(find.text('Daireme Özel Sanal IBAN (1. Öncelik)'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(VirtualIbanCard),
          matching: find.text('Kopyala'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('tenant sees only their own payer name without owner heading', (
    tester,
  ) async {
    final controller = _controllerWithCriteria(
      role: UserRole.homeResident,
      fullName: 'Deniz Kiracı',
      payerNames: const ['Deniz Kiracı', 'Malik Ayşe Yılmaz'],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: UnitMatchingCriteriaCard(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kayıtlı Gönderen Adı'), findsOneWidget);
    expect(find.text('Kayıtlı Gönderen Adı / Malik'), findsNothing);
    expect(find.text('Deniz Kiracı'), findsOneWidget);
    expect(find.text('Malik Ayşe Yılmaz'), findsNothing);
    expect(find.text('Düzenle'), findsNothing);
  });

  testWidgets('tenant sees own name even when matched with Turkish casing', (
    tester,
  ) async {
    final controller = _controllerWithCriteria(
      role: UserRole.homeResident,
      fullName: 'Işık Çağlar',
      payerNames: const ['ışık çağlar', 'Malik Ayşe Yılmaz'],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: UnitMatchingCriteriaCard(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ışık çağlar'), findsOneWidget);
    expect(find.text('Malik Ayşe Yılmaz'), findsNothing);
  });

  testWidgets(
    'tenant sees no payer chip when their own name is not registered',
    (tester) async {
      final controller = _controllerWithCriteria(
        role: UserRole.homeResident,
        fullName: 'Deniz Kiracı',
        payerNames: const ['Malik Ayşe Yılmaz'],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: UnitMatchingCriteriaCard(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Deniz Kiracı'), findsNothing);
      expect(find.text('Malik Ayşe Yılmaz'), findsNothing);
    },
  );

  testWidgets('owner still sees all payer names and edit button', (
    tester,
  ) async {
    final controller = _controllerWithCriteria(
      role: UserRole.homeOwner,
      fullName: 'Malik Ayşe Yılmaz',
      payerNames: const ['Deniz Kiracı', 'Malik Ayşe Yılmaz'],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: UnitMatchingCriteriaCard(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kayıtlı Gönderen Adı / Malik'), findsOneWidget);
    expect(find.text('Deniz Kiracı'), findsOneWidget);
    expect(find.text('Malik Ayşe Yılmaz'), findsOneWidget);
    expect(find.text('Düzenle'), findsOneWidget);
  });
}
