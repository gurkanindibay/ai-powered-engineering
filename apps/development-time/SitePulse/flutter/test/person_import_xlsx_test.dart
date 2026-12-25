@Tags(['residents'])
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_data/data/services/person_directory_api.dart';
import 'package:sitepulse/person_import_xlsx.dart';

void main() {
  // covers: SC-12-09-01
  test('the Excel template reads back as the import columns plus one example row', () {
    final csv = PersonImportXlsx.toCsv(PersonImportXlsx.buildTemplate());
    final lines = csv.split('\n');
    expect(lines, hasLength(2));
    expect(lines.first.split(';'), personImportColumns);
    expect(lines[1], startsWith('A Blok;12;3;Ayşe Yılmaz;ayse@ornek.com;'));
    expect(lines[1].split(';'), hasLength(12));
  });

  // covers: SC-12-09-02
  test('a file that is not a workbook is rejected', () {
    expect(() => PersonImportXlsx.toCsv(PersonImportXlsx.buildTemplate().sublist(0, 10)), throwsFormatException);
  });

  // covers: SC-12-09-10
  test('XML character references are decoded, once', () {
    const sheet = '<worksheet><sheetData><row r="1">'
        '<c r="A1" t="s"><v>0</v></c>'
        '<c r="B1" t="inlineStr"><is><t>hay&#x131;r</t></is></c>'
        '<c r="C1" t="str"><v>&amp;#231;</v></c>'
        '</row></sheetData></worksheet>';
    const shared = '<sst><si><t>Ali Ko&#231; I&#351;&#305;k</t></si></sst>';
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('xl/worksheets/sheet1.xml', utf8.encode(sheet)))
      ..addFile(ArchiveFile.bytes('xl/sharedStrings.xml', utf8.encode(shared)));

    final csv = PersonImportXlsx.toCsv(Uint8List.fromList(ZipEncoder().encode(archive)));

    expect(csv, 'Ali Koç Işık;hayır;"&#231;"');
  });

  test('only .xlsx names are treated as Excel', () {
    expect(PersonImportXlsx.isXlsx('Kisiler.XLSX'), isTrue);
    expect(PersonImportXlsx.isXlsx('kisiler.csv'), isFalse);
  });
}
