// CSV of opening debts and credits (SPEC-010 Q6). One row per debt or credit.
import 'package:decimal/decimal.dart';

import '../formatting/money_formatter.dart';
import '../models/opening_balance_models.dart';

const openingCsvColumns = [
  'blok',
  'daire_no',
  'borclu',
  'tur',
  'ay',
  'vade',
  'anapara',
  'gecikme',
  'not',
];

/// The template: the header and two example rows.
String openingCsvTemplate() =>
    '\uFEFF${openingCsvColumns.join(';')}\n'
    'A Blok;1;Malik;Borç;2026-02;10.02.2026;900,00;90,00;Eski defter\n'
    'A Blok;2;Malik;Alacak;;;600,00;;\n';

/// One data row of the file: a [line], or the [error] that refuses it.
class OpeningCsvRow {
  final int number;
  final String flat;
  final OpeningLine? line;
  final String? error;

  const OpeningCsvRow({
    required this.number,
    required this.flat,
    this.line,
    this.error,
  });
}

/// Fields split on `;` (or `,` when the header has no `;`), with `"` quoting.
List<String> _split(String text, String separator) {
  final fields = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (char == '"') {
      if (quoted && i + 1 < text.length && text[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (char == separator && !quoted) {
      fields.add(field.toString().trim());
      field.clear();
    } else {
      field.write(char);
    }
  }
  fields.add(field.toString().trim());
  return fields;
}

DateTime? _date(String text) {
  final match = RegExp(
    r'^(?:(\d{4})-(\d{2})-(\d{2})|(\d{1,2})\.(\d{1,2})\.(\d{4}))$',
  ).firstMatch(text);
  if (match == null) return null;
  final iso = match.group(1) != null;
  final year = int.parse(match.group(iso ? 1 : 6)!);
  final month = int.parse(match.group(iso ? 2 : 5)!);
  final day = int.parse(match.group(iso ? 3 : 4)!);
  final date = DateTime(year, month, day);
  return date.month == month && date.day == day ? date : null;
}

String _fold(String text) => text
    .replaceAll('İ', 'i')
    .replaceAll('I', 'ı')
    .toLowerCase()
    .replaceAll('ç', 'c')
    .replaceAll('ı', 'i')
    .trim();

Decimal? _money(String text) {
  final amount = MoneyFormatter.tryParse(text);
  if (amount == null || amount < Decimal.zero || amount.scale > 2) return null;
  return amount;
}

/// Reads the file against the site's [units]; the header row is required.
List<OpeningCsvRow> parseOpeningCsv(
  String text, {
  required List<OpeningUnit> units,
  required DateTime openingDate,
}) {
  final lines = text
      .replaceFirst('\uFEFF', '')
      .split(RegExp(r'\r?\n'))
      .where((line) => line.trim().isNotEmpty)
      .toList();
  if (lines.isEmpty) return const [];
  final separator = lines.first.contains(';') ? ';' : ',';
  final header = _split(lines.first, separator).map(_fold).toList();
  if (header.join(';') != openingCsvColumns.join(';')) {
    return [
      OpeningCsvRow(
        number: 1,
        flat: '',
        error: 'Başlık satırı ${openingCsvColumns.join(';')} olmalıdır.',
      ),
    ];
  }
  final kinds = <(String, OpeningDebtor), OpeningLineKind>{};
  return [
    for (var index = 1; index < lines.length; index++)
      _oneKind(
        _row(index + 1, _split(lines[index], separator), units, openingDate),
        kinds,
      ),
  ];
}

/// A flat's debtor has debts or a credit, never both: refuses the later row.
OpeningCsvRow _oneKind(
  OpeningCsvRow row,
  Map<(String, OpeningDebtor), OpeningLineKind> kinds,
) {
  final line = row.line;
  if (line == null) return row;
  final first = kinds.putIfAbsent((line.unitId, line.debtor), () => line.kind);
  if (first == line.kind) return row;
  return OpeningCsvRow(
    number: row.number,
    flat: row.flat,
    error: 'Aynı borçlu için hem borç hem alacak girilemez.',
  );
}

OpeningCsvRow _row(
  int number,
  List<String> fields,
  List<OpeningUnit> units,
  DateTime openingDate,
) {
  String at(int i) => i < fields.length ? fields[i] : '';
  final flat = '${at(0)} ${at(1)}'.trim();
  OpeningCsvRow refuse(String message) =>
      OpeningCsvRow(number: number, flat: flat, error: message);

  final matches = units.where(
    (unit) =>
        _fold(unit.block) == _fold(at(0)) && '${unit.unitNumber}' == at(1),
  );
  if (matches.length != 1) return refuse('Daire bulunamadı.');
  final unit = matches.first;
  final debtor = switch (_fold(at(2))) {
    'malik' => OpeningDebtor.owner,
    'kiraci' => OpeningDebtor.tenant,
    _ => null,
  };
  if (debtor == null) return refuse('Borçlu "Malik" veya "Kiracı" olmalıdır.');
  if (debtor == OpeningDebtor.tenant && !unit.hasTenant) {
    return refuse('Bu dairede kiracı kaydı yok.');
  }
  final kind = switch (_fold(at(3))) {
    'borc' => OpeningLineKind.debt,
    'alacak' => OpeningLineKind.credit,
    _ => null,
  };
  if (kind == null) return refuse('Tür "Borç" veya "Alacak" olmalıdır.');
  final principal = _money(at(6));
  if (principal == null) return refuse('Geçerli bir tutar girin.');
  final lateFee = at(7).isEmpty ? Decimal.zero : _money(at(7));
  if (lateFee == null) return refuse('Geçerli bir gecikme tutarı girin.');
  final note = at(8).isEmpty ? null : at(8);
  if (kind == OpeningLineKind.credit) {
    if (principal == Decimal.zero || lateFee != Decimal.zero) {
      return refuse('Alacak sıfırdan büyük olmalı ve gecikme içermemelidir.');
    }
    return OpeningCsvRow(
      number: number,
      flat: flat,
      line: OpeningLine(
        unitId: unit.unitId,
        debtor: debtor,
        kind: kind,
        principal: principal,
        lateFee: lateFee,
        note: note,
      ),
    );
  }
  if (principal + lateFee == Decimal.zero) {
    return refuse('Borç sıfırdan büyük olmalıdır.');
  }
  if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(at(4))) {
    return refuse('Ay YYYY-AA biçiminde olmalıdır.');
  }
  final due = _date(at(5));
  if (due == null) return refuse('Vade GG.AA.YYYY biçiminde olmalıdır.');
  if (!due.isBefore(openingDate)) {
    return refuse('Vade açılış tarihinden önce olmalıdır.');
  }
  return OpeningCsvRow(
    number: number,
    flat: flat,
    line: OpeningLine(
      unitId: unit.unitId,
      debtor: debtor,
      kind: kind,
      periodKey: at(4),
      dueDate: due,
      principal: principal,
      lateFee: lateFee,
      note: note,
    ),
  );
}
