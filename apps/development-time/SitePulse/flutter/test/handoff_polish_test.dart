@Tags(['core'])
library;

import 'package:sitepulse/l10n/handoff_strings.dart';

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/ui/components/dues/dues_accrual_dialog.dart';
import 'package:sitepulse/ui/components/registration/pending_registration_warnings.dart';
import 'package:sitepulse_data/data/services/bank_file_parser.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

FlatPaymentStatus _ownedFlat({required String residentName}) =>
    FlatPaymentStatus(
      id: 'u-7',
      block: 'A Blok',
      unitNo: 7,
      residentName: residentName,
      hasOwner: true,
      ownerName: 'Ayşe Kaya',
      amountDue: Decimal.zero,
      daysOverdue: 0,
      isPaid: false,
    );

String _warningFor(FlatPaymentStatus flat) => registrationQueueWarnings(
  request: RegistrationRequestItem(
    id: '1',
    block: 'A Blok',
    unitNo: 7,
    floor: 1,
    fullName: 'Ali Yılmaz',
    email: 'ali@example.com',
    phone: '5550001122',
    isResident: true,
    duesAmount: Decimal.zero,
    timeAgoStr: '2 dk önce',
  ),
  allPending: const [],
  flats: [flat],
).single.message;

void main() {
  // covers: SC-04-04-08
  test('a flat known only by its owner is reported as owned, not occupied', () {
    // covers: SC-04-04-11
    final ownerWarning = HandoffStrings.registrationWarningRegisteredOwner(
      'Ayşe Kaya',
    );
    expect(ownerWarning, contains('kiracısı olarak kaydedilecek'));
    expect(ownerWarning, contains('malik kaydı değişmez'));
    expect(_warningFor(_ownedFlat(residentName: 'Ayşe Kaya')), ownerWarning);
    // covers: SC-04-04-12
    final residentWarning = AppStrings.registrationWarningOccupiedUnit(
      'Can Demir',
    );
    expect(residentWarning, contains('giriş hesabı verir'));
    expect(_warningFor(_ownedFlat(residentName: 'Can Demir')), residentWarning);
  });

  // covers: SC-07-07-08
  test(
    'the proposed due date is not past while the period still accepts one',
    () {
      final now = DateTime(2026, 12, 24);
      expect(
        defaultAccrualDueDate(DateTime(2026, 12), now),
        DateTime(2027, 1, 15),
      );
      expect(
        defaultAccrualDueDate(DateTime(2027, 2), now),
        DateTime(2027, 2, 15),
      );
      expect(
        defaultAccrualDueDate(DateTime(2026, 6), now),
        DateTime(2026, 6, 15),
      );
      expect(isPastDueDate(DateTime(2026, 12, 15), now), isTrue);
      expect(isPastDueDate(DateTime(2026, 12, 24), now), isFalse);
    },
  );

  // covers: SC-07-02-99
  test('inline string cells of a workbook are read', () {
    String cell(String ref, String text) =>
        '<c r="$ref" t="inlineStr"><is><t>$text</t></is></c>';
    final sheet =
        '<worksheet><sheetData><row r="17"><c r="A17" s="1"/>'
        '${cell('B17', '24.12.2026')}${cell('C17', 'A07MY')}'
        '${cell('D17', 'Aidat')}${cell('E17', '1.423,33')}'
        '</row></sheetData></worksheet>';
    final bytes = utf8.encode(sheet);
    final archive = Archive()
      ..addFile(ArchiveFile('xl/worksheets/sheet1.xml', bytes.length, bytes));

    final rows = BankFileParser.parseXlsxBytes(
      ZipEncoder().encodeBytes(archive),
    );

    expect(rows.single.description, 'Aidat');
    expect(rows.single.amount, Decimal.parse('1423.33'));
  });

  // covers: SC-03-03-07
  test('the expiry of a temporary password is printed with date and time', () {
    expect(
      HandoffStrings.temporaryPasswordValidUntil(DateTime(2027, 1, 3, 9, 5)),
      'Geçici şifre son geçerlilik: 03.01.2027 09:05',
    );
  });
}
