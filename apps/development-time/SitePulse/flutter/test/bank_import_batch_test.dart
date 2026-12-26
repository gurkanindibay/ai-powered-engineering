import 'dart:convert';
import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/reconciliation/view_models/reconciliation_controller.dart';
import 'package:sitepulse_data/data/services/bank_file_parser.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

Decimal _d(String v) => Decimal.parse(v);

String _mt940(String date, String name) =>
    ':20:S1\n:61:${date}C1500,00NTRFNONREF\n:86:Gönderen: $name, D:4 aidat\n-';

void main() {
  // covers: SC-07-02-91
  test('SC-07-02-91 MT940 lines without a bank reference get a content id', () {
    final first = BankFileParser.parseText(_mt940('261018', 'Ayşe Kaya'));
    final next = BankFileParser.parseText(_mt940('261118', 'Gül Tanrıverdi'));
    final again = BankFileParser.parseText(_mt940('261118', 'Gül Tanrıverdi'));
    expect(next.single.rawId, isNot(first.single.rawId));
    expect(again.single.rawId, next.single.rawId);
  });

  // The Rust parser asserts the same id for the same line.
  // covers: SC-07-02-91
  test('SC-07-02-91 content id matches the Rust parser', () {
    final rows = BankFileParser.parseText(':20:S\n:61:261118C1500,00NTRFNONREF\n:86:Gul aidat\n-');
    expect(rows.single.rawId, 'AUTO-439484f3dda72ab5');
  });

  // covers: SC-07-02-93
  test('SC-07-02-93 a data row naming the columns keeps the column mapping', () {
    final rows = BankFileParser.parseText(
      'Tarih;Referans;Açıklama;Tutar\n'
      '18.11.2026;A1;tarih ve tutar düzeltme;10,00\n'
      '18.11.2026;A2;b;20,00\n',
    );
    expect(rows.map((r) => r.rawId), ['A1', 'A2']);
  });

  // covers: SC-07-02-92
  test('SC-07-02-92 quoted comma CSV reads the amount column, not the date', () {
    final rows = BankFileParser.parseText(
      '"Tarih","Referans","Açıklama","Tutar"\n'
      '"18.11.2026","A001","Gönderen: Ayşe Kaya, A Blok Daire 1 aidat","1.500,00"\n'
      '"19.11.2026","A005","Asansör bakım faturası ödemesi","-3.000,00"\n',
    );
    expect(rows.map((r) => r.amount), [_d('1500'), _d('3000')]);
    expect(rows.map((r) => r.isIncoming), [true, false]);
    expect(rows.first.date, DateTime(2026, 11, 18));
    expect(rows.first.rawId, 'A001');
    expect(rows.first.description, 'Gönderen: Ayşe Kaya, A Blok Daire 1 aidat');
  });

  // covers: SC-07-02-93
  test('SC-07-02-93 an unreadable amount is listed, never guessed', () {
    final report = BankFileParser.parseTextReport(
      'Tarih;Referans;Açıklama;Tutar\n'
      '18.11.2026;A1;a;1500.00 TL\n'
      '18.11.2026;A2;b;2,250.00\n'
      '18.11.2026;A3;c;bin beş yüz\n'
      '18.11.2026;A4;d;0,00\n'
      '18.11.2026;A5;e\n',
    );
    expect(report.rows.map((r) => r.amount), [_d('1500')]);
    expect(report.skipped.map((s) => s.lineNumber), [3, 4, 5, 6]);
    expect(report.lineCount, 5);
  });

  // covers: SC-07-02-93
  test('SC-07-02-93 pasted lines never take money from their date', () {
    final rows = BankFileParser.parseText(
      '18.11.2026 Burak Şahin A Blok Daire 3 aidat 1.500,00 TL\n'
      '19.11.2026 Burak Şahin A Blok Daire 3 aidat 1500 TL\n',
    );
    expect(rows.map((r) => r.amount), [_d('1500'), _d('1500')]);
    expect(rows.map((r) => r.date), [DateTime(2026, 11, 18), DateTime(2026, 11, 19)]);
  });

  // covers: SC-07-02-94
  test('SC-07-02-94 Windows-1254 bytes keep their Turkish letters', () {
    const text = 'Tarih;Açıklama;Tutar\n'
        '18.11.2026;Gönderen: Işıl Güneş, ödeme İĞŞ;1500,00\n';
    const cp1254 = {'ğ': 0xF0, 'Ğ': 0xD0, 'ı': 0xFD, 'İ': 0xDD, 'ş': 0xFE, 'Ş': 0xDE};
    final bytes = Uint8List.fromList(
      text.split('').map((c) => cp1254[c] ?? c.codeUnitAt(0)).toList(),
    );
    final row = BankFileParser.parseBytes(fileName: 'e.csv', bytes: bytes).single;
    expect(row.description, 'Gönderen: Işıl Güneş, ödeme İĞŞ');
    expect(row.senderName, 'Işıl Güneş');
    final utf = BankFileParser.parseBytes(
      fileName: 'e.csv',
      bytes: Uint8List.fromList(utf8.encode(text)),
    ).single;
    expect(utf.description, row.description);
  });

  // covers: SC-07-02-95
  test('SC-07-02-95 impossible dates and malformed MT940 lines are listed', () {
    final mt = BankFileParser.parseTextReport(
      ':20:S\n'
      ':61:261345C1500,00NTRFNONREF\n:86:a\n'
      ':61:261118C1500.00NTRFNONREF\n:86:b\n'
      ':61:261118C1500,00NTRFNONREF\n:86:c\n-',
    );
    expect(mt.rows, hasLength(1));
    expect(mt.skipped.map((s) => s.lineNumber), [2, 4]);
    expect(mt.lineCount, 3);

    final csv = BankFileParser.parseTextReport(
      'Tarih;Açıklama;Tutar\n31.02.2027;a;100,00\n',
    );
    expect(csv.rows, isEmpty);
    expect(csv.skipped.single.lineNumber, 2);
    expect(BankFileParser.parseText('31.02.2027 aidat 100,00 TL'), isEmpty);
  });

  // covers: SC-07-02-96
  test('SC-07-02-96 a line uploaded again keeps its row; a rejected one is done', () {
    ReconciliationQueueItem stored(String matchId, String ref, String status) =>
        ReconciliationQueueItem(
          matchId: matchId,
          transaction: BankStatementParsedItem(
            transactionId: ref,
            date: DateTime(2026, 11, 18),
            amount: _d('250'),
            currency: 'TRY',
            description: 'bilinmeyen',
          ),
          confidenceScore: 0,
          amountMatchesBalance: false,
          status: status,
        );
    final queue = ReconciliationController.buildQueueFromRows(
      [
        for (final ref in ['A004', 'A005', 'A006'])
          (
            rawId: ref,
            date: DateTime(2026, 11, 18),
            amount: _d('250'),
            description: 'bilinmeyen',
            senderName: null,
            isIncoming: true,
          ),
      ],
      fallbackPrefix: 'FILE-ROW',
      existingQueue: [
        stored('WAITING', 'A004', 'ESLESTIRILEMEDI'),
        stored('REJECTED', 'A005', 'REDDEDILDI'),
      ],
      flatsList: const [],
      processedTransactionIds: {},
      processedUnitKeys: {},
    );
    expect(queue[0].matchId, 'WAITING');
    expect(queue[0].status, 'ESLESTIRILEMEDI');
    expect(queue[1].matchId, 'REJECTED');
    expect(queue[1].isAlreadyUploaded, isTrue);
    expect(queue[2].matchId, isNot(anyOf('WAITING', 'REJECTED')));
  });
}
