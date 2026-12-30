@Tags(['core'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/registration/pending_registration_warnings.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

RegistrationRequestItem _req({
  required String id,
  String block = 'A Blok',
  int unitNo = 1,
  String email = 'ali@example.com',
  bool isResident = true,
}) => RegistrationRequestItem(
  id: id,
  block: block,
  unitNo: unitNo,
  floor: 1,
  fullName: 'Ali Yilmaz',
  email: email,
  phone: '5550001122',
  isResident: isResident,
  duesAmount: Decimal.zero,
  timeAgoStr: '2 dk önce',
);

FlatPaymentStatus _flat({
  String block = 'A Blok',
  int unitNo = 1,
  String residentName = '',
  String? ownerName,
}) => FlatPaymentStatus(
  id: 'u-$block-$unitNo',
  block: block,
  unitNo: unitNo,
  residentName: residentName,
  hasOwner: ownerName != null,
  ownerName: ownerName ?? '',
  amountDue: Decimal.zero,
  billedAmount: Decimal.zero,
  collectedAmount: Decimal.zero,
  daysOverdue: 0,
  isPaid: true,
);

void main() {
  // covers: SC-04-04-02
  test('flags duplicate pending registration across block label formatting and email case', () {
    final first = _req(id: 'r-1', block: 'A Blok', email: 'Ali@Example.com');
    final second = _req(id: 'r-2', block: 'A', email: 'ali@example.com');
    final warnings = registrationQueueWarnings(
      request: first,
      allPending: [first, second],
      flats: [_flat(block: 'A Blok', unitNo: 1)],
    );

    expect(warnings.map((w) => w.code), ['duplicate']);
    expect(warnings.first.message, AppStrings.registrationWarningDuplicate);
  });

  test('flags missing unit when flat does not exist at the site', () {
    final req = _req(id: 'r-3', block: 'Z Blok', unitNo: 99);
    final warnings = registrationQueueWarnings(
      request: req,
      allPending: [req],
      flats: [_flat(block: 'A Blok', unitNo: 1)],
    );

    expect(warnings.map((w) => w.code), ['missing_unit']);
    expect(warnings.first.message, AppStrings.registrationWarningMissingUnit);
  });

  test('flags occupied unit and names the current resident', () {
    final req = _req(id: 'r-4', block: 'A Blok', unitNo: 2);
    final warnings = registrationQueueWarnings(
      request: req,
      allPending: [req],
      flats: [_flat(block: 'A Blok', unitNo: 2, residentName: 'Ayse Demir')],
    );

    expect(warnings.map((w) => w.code), ['occupied_unit']);
    expect(
      warnings.first.message,
      AppStrings.registrationWarningOccupiedUnit('Ayse Demir'),
    );
  });

  // covers: SC-04-05-07
  test('does not claim a name match is a verified tenant', () {
    final request = _req(id: 'r-current');
    final warnings = registrationQueueWarnings(
      request: request,
      allPending: [request],
      flats: [_flat(residentName: 'Ali Yılmaz')],
    );
    expect(warnings.single.code, 'occupied_unit');
    expect(warnings.single.message, contains('Ali Yılmaz'));
  });

  // covers: SC-04-04-07
  test('an owner application for an owned flat is refused up front', () {
    final req = _req(id: 'r-7', unitNo: 3, isResident: false);
    final flats = [
      _flat(
        block: 'A Blok',
        unitNo: 3,
        residentName: 'Burak Şahin',
        ownerName: 'Burak Şahin',
      ),
    ];
    final warnings = registrationQueueWarnings(
      request: req,
      allPending: [req],
      flats: flats,
    );

    expect(warnings.map((w) => w.code), [ownerExistsWarningCode]);
    expect(warnings.single.message, contains('Mülk Devri'));
    expect(
      AppStrings.localizeBackendMessage(
        'Enter a block and flat number that identify one existing flat at this site.',
      ),
      contains('sitede bulunamadı'),
    );
  });

  test(
    'returns no warnings for unique pending request on an empty existing flat',
    () {
      final req = _req(id: 'r-5', block: 'A Blok', unitNo: 3);
      final warnings = registrationQueueWarnings(
        request: req,
        allPending: [req],
        flats: [_flat(block: 'A Blok', unitNo: 3)],
      );

      expect(warnings, isEmpty);
    },
  );

  testWidgets('PendingRegistrationWarnings renders warning text', (
    tester,
  ) async {
    final req = _req(id: 'r-6', block: 'A Blok', unitNo: 1);
    final warnings = registrationQueueWarnings(
      request: req,
      allPending: [
        req,
        _req(id: 'r-7', block: 'A Blok', unitNo: 1),
      ],
      flats: [_flat(block: 'A Blok', unitNo: 1, residentName: 'Mehmet Kaya')],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PendingRegistrationWarnings(
            requestId: req.id,
            warnings: warnings,
          ),
        ),
      ),
    );

    expect(find.text(AppStrings.registrationWarningDuplicate), findsOneWidget);
    expect(
      find.text(AppStrings.registrationWarningOccupiedUnit('Mehmet Kaya')),
      findsOneWidget,
    );
  });
}
