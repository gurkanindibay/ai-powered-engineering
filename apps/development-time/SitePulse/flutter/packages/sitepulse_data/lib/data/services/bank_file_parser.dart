import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:decimal/decimal.dart';

import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/skipped_bank_line.dart';

export 'package:sitepulse_domain/domain/models/skipped_bank_line.dart';

class ParsedBankRow {
  final String rawId;
  final DateTime date;
  final Decimal amount;
  final String description;
  final String? senderName;
  final String? paymentNote;
  final bool isIncoming;

  ParsedBankRow({
    required this.rawId,
    required this.date,
    required this.amount,
    required this.description,
    this.senderName,
    this.paymentNote,
    this.isIncoming = true,
  });

  /// The fields roster matching reads.
  ({String rawId, DateTime date, Decimal amount, String description, String? senderName, bool isIncoming}) get match =>
      (rawId: rawId, date: date, amount: amount, description: description, senderName: senderName, isIncoming: isIncoming);
}

/// The rows read from a statement and every line that was left out.
class BankParseReport {
  final List<ParsedBankRow> rows = [];
  final List<SkippedBankLine> skipped = [];

  /// Transaction lines found in the file.
  int get lineCount => rows.length + skipped.length;

  void _skip(int lineNumber, String reason, String content) => skipped.add(
    SkippedBankLine(lineNumber: lineNumber, reason: reason, content: content),
  );
}

class BankFileParser {
  static final _ibanColumn = RegExp(r'^TR(?:[\s-]*[0-9]){24}$', caseSensitive: false);
  static final _leadingIban = RegExp(
    r'^TR(?:[\s-]*[0-9]){24}(?:\s+|$)',
    caseSensitive: false,
  );
  static const _badAmount = 'Tutar okunamadı';
  static const _badDate = 'Tarih okunamadı veya takvimde yok';
  /// Parses raw bytes of .xlsx, .xls, or text/csv bank statements.
  static List<ParsedBankRow> parseBytes({
    required String fileName,
    required Uint8List bytes,
  }) => parseBytesReport(fileName: fileName, bytes: bytes).rows;

  static BankParseReport parseBytesReport({
    required String fileName,
    required Uint8List bytes,
  }) {
    if (fileName.toLowerCase().endsWith('.xlsx')) {
      return _parseXlsxReport(bytes);
    }
    // Plain text, CSV, or exported XLS text
    return parseTextReport(decodeText(bytes));
  }

  /// UTF-8 when the bytes are valid UTF-8, else Windows-1254 (the Turkish
  /// Windows default, a superset of ISO-8859-9's letters).
  static String decodeText(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return String.fromCharCodes(bytes.map((b) => _cp1254[b] ?? b));
    }
  }

  static const _cp1254 = <int, int>{
    0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026,
    0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160,
    0x8B: 0x2039, 0x8C: 0x0152, 0x91: 0x2018, 0x92: 0x2019, 0x93: 0x201C,
    0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014, 0x98: 0x02DC,
    0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153, 0x9F: 0x0178,
    0xD0: 0x011E, 0xDD: 0x0130, 0xDE: 0x015E, 0xF0: 0x011F, 0xFD: 0x0131,
    0xFE: 0x015F,
  };

  /// Parses OpenXML XLSX binary (e.g. Kuveyt Türk hesap-ekstresi.xlsx)
  static List<ParsedBankRow> parseXlsxBytes(Uint8List bytes) =>
      _parseXlsxReport(bytes).rows;

  static BankParseReport _parseXlsxReport(Uint8List bytes) {
    final report = BankParseReport();
    final results = report.rows;
    try {
      final archive = ZipDecoder().decodeBytes(bytes);

      // 1. Shared Strings
      final sharedStrings = <String>[];
      final sharedFile = archive.findFile('xl/sharedStrings.xml');
      if (sharedFile != null) {
        final xmlStr = utf8.decode(sharedFile.content as List<int>, allowMalformed: true);
        final siReg = RegExp(r'<si>(.*?)</si>', dotAll: true);
        final tReg = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true);
        for (final siMatch in siReg.allMatches(xmlStr)) {
          final block = siMatch.group(1) ?? '';
          final textParts = tReg.allMatches(block).map((m) => m.group(1) ?? '').join();
          sharedStrings.add(textParts);
        }
      }

      // 2. Worksheet sheet1.xml
      final sheetFile = archive.findFile('xl/worksheets/sheet1.xml');
      if (sheetFile == null) return report;

      final sheetXml = utf8.decode(sheetFile.content as List<int>, allowMalformed: true);
      final rowReg = RegExp(r'<row\s+r="(\d+)"[^>]*>(.*?)</row>', dotAll: true);
      // A self-closing (empty) cell must not swallow the one after it.
      final cReg = RegExp(r'<c\s+([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true);
      final inlineTextReg = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true);

      for (final rowMatch in rowReg.allMatches(sheetXml)) {
        final rowNum = int.parse(rowMatch.group(1)!);
        if (rowNum < 17) continue; // Skip account headers

        final rowContent = rowMatch.group(2) ?? '';
        final cellMap = <String, String>{};

        for (final cMatch in cReg.allMatches(rowContent)) {
          final attrs = cMatch.group(1)!;
          final body = cMatch.group(2) ?? '';

          final colMatch = RegExp(r'r="([A-Z]+)\d+"').firstMatch(attrs);
          if (colMatch == null) continue;
          final col = colMatch.group(1)!;

          final isShared = attrs.contains('t="s"');
          final vMatch = RegExp(r'<v>(.*?)</v>').firstMatch(body);
          final rawVal = vMatch?.group(1) ?? '';

          // Inline strings keep their text in the cell instead of sharedStrings.
          String finalVal = attrs.contains('t="inlineStr"')
              ? inlineTextReg.allMatches(body).map((m) => m.group(1) ?? '').join()
              : rawVal;
          if (isShared && int.tryParse(rawVal) != null) {
            final idx = int.parse(rawVal);
            if (idx < sharedStrings.length) {
              finalVal = sharedStrings[idx];
            }
          }
          cellMap[col] = finalVal.trim();
        }

        // Kuveyt Turk specific columns:
        // Col B: Date (Excel serial like 46216)
        // Col C: Reference Code (e.g. A07MY)
        // Col D: Description
        // Col E: Amount
        final dateVal = cellMap['B'] ?? cellMap['A'] ?? '';
        final refCode = cellMap['C'] ?? cellMap['B'] ?? 'TXN-$rowNum';
        final desc = cellMap['D'] ?? cellMap['C'] ?? '';
        final amtStr = cellMap['E'] ?? cellMap['D'] ?? '';

        if (desc.isEmpty || amtStr.isEmpty) continue;
        if (desc.toLowerCase().contains('devir bakiyesi') || desc.toLowerCase().contains('açıklama')) {
          continue;
        }

        // Parse date (Excel date serial or a written calendar date)
        final intDate = int.tryParse(dateVal);
        final DateTime? parsedDate =
            intDate != null && intDate > 30000 && intDate < 60000
            // Excel epoch: Dec 30 1899
            ? DateTime(1899, 12, 30 + intDate)
            : _tryParseDate(dateVal);

        // Parse amount
        // Text cells use Turkish grouping (`1.423,33`); numeric cells use a
        // plain dot (`1423.33`). parseAmount handles both.
        final unsignedAmt = parseAmount(amtStr);
        if (parsedDate == null || unsignedAmt == null || unsignedAmt == Decimal.zero) {
          report._skip(
            rowNum,
            parsedDate == null ? _badDate : _badAmount,
            '$dateVal $desc $amtStr',
          );
          continue;
        }
        final amt = amtStr.trim().startsWith('-') ? -unsignedAmt : unsignedAmt;

        // Extract sender name from Turkish bank format:
        // e.g. "Para Transferi, Gönderen: ALAETTİN ÇELİK  , Alıcı: GÜRKAN İNDİBAY..."
        // e.g. "sait - Gönderen:SAİT ŞENER, Alıcı:gürkan indibay, FAST..."
        final sender = senderOf(desc);

        // Extract payment note
        String? note;
        if (desc.contains(' - Gönderen:')) {
          note = desc.split(' - Gönderen:').first.trim();
        }

        final isIncoming = amt > Decimal.zero;

        results.add(ParsedBankRow(
          rawId: refCode.isNotEmpty ? refCode : 'KT-$rowNum',
          date: parsedDate,
          amount: amt.abs(),
          description: desc,
          senderName: sender,
          paymentNote: note,
          isIncoming: isIncoming,
        ));
      }
    } catch (e) {
      report._skip(0, 'Excel dosyası okunamadı', '');
    }

    return report;
  }

  // Stop the sender name before a flat hint, such as "SELİN DEMİR D:2"
  // or "A BLOK Daire 4", or before the next statement field.
  static final _senderMarker = RegExp(
    r'Gönderen:\s*([A-ZÇĞİÖŞÜa-zçğıöşü\s]+?)(?=,|\*|Alıcı:|\s+(?:[A-ZÇĞİÖŞÜ]\s+(?:BLOK\s+)?)?(?:D|Da[iİıI]re)\s*[:.]?\s*\d|$)',
    caseSensitive: false,
  );
  static final _nameWord = RegExp(r'^[A-Za-zÇĞİÖŞÜçğıöşü]{2,}$');

  /// Transfer words in front of the name, which are not part of it.
  static const _channelWords = {'havale', 'eft', 'fast', 'gelen', 'giden'};

  /// Words that end the name part of a statement description.
  static const _nonNameWords = {
    'aidat', 'aidati', 'daire', 'blok', 'no', 'kira', 'odeme', 'odemesi',
    'aciklama', 'aciklamasi', 'transfer', 'transferi', 'para', 'site', 'apt',
    'apartman', 'apartmani', 'yonetimi', 'demirbas', 'avans', 'ucret', 'ucreti',
    'banka', 'masraf', 'masrafi', 'fatura', 'faturasi', 'elektrik', 'asansor',
    'ocak', 'subat', 'mart', 'nisan', 'mayis', 'haziran', 'temmuz', 'agustos',
    'eylul', 'ekim', 'kasim', 'aralik',
  };

  /// Who sent the money: the bank's "Gönderen:" field, or else the name (two to
  /// four words) the description starts with. Null when it starts with no name.
  static String? senderOf(String description) {
    final marked = _senderMarker.firstMatch(description)?.group(1)?.trim();
    if (marked != null && marked.isNotEmpty) return marked;

    final name = <String>[];
    for (final word in description.split(RegExp(r'[\s\-/*]+'))) {
      if (word.isEmpty) continue;
      final folded = _normalizeHeader(word);
      if (name.isEmpty && _channelWords.contains(folded)) continue;
      if (!_nameWord.hasMatch(word) || _nonNameWords.contains(folded)) break;
      name.add(word);
    }
    return name.length >= 2 && name.length <= 4 ? name.join(' ') : null;
  }

  /// Normalises a statement amount (`1.423,33`, `1423,33`, `1423.33`,
  /// `₺1.423,33`) with the shared [MoneyFormatter.tryParse] rule.
  static Decimal? parseAmount(String raw) => MoneyFormatter.tryParse(raw.replaceAll('-', ''));

  /// True when [content] carries SWIFT MT940 transaction tags.
  static bool isMt940(String content) => content.contains(':61:') && content.contains(':86:');

  static final _mt940Line61 = RegExp(
    r':61:\s*(\d{2})(\d{2})(\d{2})(?:\d{4})?(RC|RD|CR|DR|C|D)[A-Z]?([0-9]+,[0-9]{0,2})([^\n]*)',
  );
  static final _mt940Line86 = RegExp(r':86:\s*(.+?)(?=(?:\r?\n:[0-9]{2}[A-Z]?:)|\r?\n-\s*$|$)', dotAll: true);

  /// Parses every `:61:` statement line of an MT940 statement, pairing it with
  /// the `:86:` narrative that follows it.
  ///
  /// `C`/`CR`/`RD` entries are credits (incoming); `D`/`DR`/`RC` are debits.
  /// The value date (`YYMMDD`) becomes [ParsedBankRow.date]; the bank
  /// reference after `//` becomes [ParsedBankRow.rawId] when present, else the
  /// id is derived from the line's content, so that it is the same when the
  /// line is uploaded again and different for another payment.
  static List<ParsedBankRow> parseMt940(String content) =>
      _parseMt940Report(content).rows;

  static BankParseReport _parseMt940Report(String content) {
    final report = BankParseReport();
    final fallbackCounts = <String, int>{};
    final entries = ':61:'.allMatches(content).toList();
    for (var i = 0; i < entries.length; i++) {
      final start = entries[i].start;
      final nextStart = i + 1 < entries.length ? entries[i + 1].start : content.length;
      final lineNumber = '\n'.allMatches(content.substring(0, start)).length + 1;
      final statementLine = content.substring(start, nextStart).split('\n').first.trim();

      final m61 = _mt940Line61.matchAsPrefix(content, start);
      if (m61 == null) {
        report._skip(lineNumber, ':61: satırı okunamadı (tarih, yön veya tutar)', statementLine);
        continue;
      }
      final date = _calendarDate(
        2000 + int.parse(m61.group(1)!),
        int.parse(m61.group(2)!),
        int.parse(m61.group(3)!),
      );
      if (date == null) {
        report._skip(lineNumber, _badDate, statementLine);
        continue;
      }
      final rawAmount = m61.group(5)!;
      // MT940 allows a bare trailing comma (`1423,` means 1423,00).
      final amount = parseAmount(rawAmount.endsWith(',') ? '${rawAmount}00' : rawAmount);
      if (amount == null || amount == Decimal.zero) {
        report._skip(lineNumber, _badAmount, statementLine);
        continue;
      }

      final m86 = _mt940Line86.firstMatch(content.substring(m61.end, nextStart));
      final narrative = (m86?.group(1) ?? '').replaceAll(RegExp(r'\s*\r?\n\s*'), ' ').trim();

      final mark = m61.group(4)!;
      final isIncoming = mark == 'C' || mark == 'CR' || mark == 'RD';
      final tail = (m61.group(6) ?? '').trim();
      final refIndex = tail.indexOf('//');
      final reference = refIndex >= 0 ? tail.substring(refIndex + 2).trim() : '';
      final description = narrative.isNotEmpty ? narrative : tail;

      report.rows.add(ParsedBankRow(
        rawId: reference.isNotEmpty
            ? reference
            : _nextFallbackId(
                fallbackCounts,
                '${_isoDate(date)}|$amount|$description',
              ),
        date: date,
        amount: amount,
        description: description,
        senderName: senderOf(narrative),
        isIncoming: isIncoming,
      ));
    }
    return report;
  }

  /// Parses MT940, CSV/TSV, or free-form statement text.
  static List<ParsedBankRow> parseText(String content) =>
      parseTextReport(content).rows;

  /// Like [parseText], and lists every line that was not imported. An amount or
  /// date is never guessed from another column.
  static BankParseReport parseTextReport(String content) {
    if (isMt940(content)) return _parseMt940Report(content);
    final report = BankParseReport();
    final lines = content.split('\n');

    String? headerDelim;
    int? dateCol;
    int? refCol;
    int? descCol;
    int? amountCol;

    final Map<String, int> fallbackCounts = {};

    for (var index = 0; index < lines.length; index++) {
      final line = lines[index].replaceAll('\uFEFF', '').trim();
      if (line.isEmpty) continue;
      final lineNumber = index + 1;
      final lower = line.toLowerCase();
      // Skip header lines (and capture column positions when delimited)
      if ((lower.contains('tarih') || lower.contains('date')) &&
          (lower.contains('tutar') || lower.contains('amount') || lower.contains('bakiye') || lower.contains('alacak'))) {
        final delim = _detectDelimiter(line);
        final fields = delim == null ? const <String>[] : _splitDelimited(line, delim);
        // A row with an amount is data whose text happens to name the columns.
        if (delim != null && fields.every((f) => _tryParseSignedAmount(f) == null)) {
          headerDelim = delim;
          final headers = fields.map(_normalizeHeader).toList();
          dateCol = _findHeaderIndex(headers, const ['tarih', 'date', 'islem tarihi', 'valor']);
          refCol = _findHeaderIndex(headers, const [
            'referans',
            'referans no',
            'reference',
            'reference no',
            'ref',
            'islem no',
            'dekont no',
            'fis no',
            'transaction id',
            'txnid',
          ]);
          descCol = _findHeaderIndex(headers, const ['aciklama', 'description', 'detay', 'detail', 'islem aciklamasi']);
          amountCol = _findHeaderIndex(headers, const ['tutar', 'amount', 'alacak', 'miktar', 'credit']);
          continue;
        }
        if (delim == null) continue;
      }
      if (lower.contains('müşteri numarası') || lower.contains('büyük mükellefler') || lower.contains('hesap özeti')) {
        continue;
      }

      final amountColumn = amountCol;
      if (headerDelim != null && amountColumn != null) {
        // The header names the columns: read only those.
        final cols = _splitDelimited(line, headerDelim);
        String at(int? i) => i != null && i < cols.length ? cols[i] : '';
        final amount = _tryParseSignedAmount(at(amountColumn));
        final date = dateCol == null ? DateTime.now() : _tryParseDate(at(dateCol));
        if (amount == null || date == null) {
          report._skip(lineNumber, amount == null ? _badAmount : _badDate, line);
          continue;
        }
        final description = at(descCol).isNotEmpty ? at(descCol) : line;
        final desc = _includeIbanColumns(description, cols);
        final ref = at(refCol);
        report.rows.add(ParsedBankRow(
          rawId: ref.isNotEmpty
              ? ref
              : _nextFallbackId(fallbackCounts, '${at(dateCol)}|${amount.abs()}|$description'),
          date: date,
          amount: amount.abs(),
          description: desc,
          senderName: senderOf(description),
          isIncoming: amount > Decimal.zero,
        ));
        continue;
      }

      if (_impossibleDate(line)) {
        report._skip(lineNumber, _badDate, line);
        continue;
      }

      final delim = _detectDelimiter(line);
      if (delim != null) {
        final row = _parseUnlabelledColumns(_splitDelimited(line, delim), fallbackCounts);
        if (row != null) {
          report.rows.add(row);
          continue;
        }
      }

      // Free-form line: dates are removed first so they are never read as money.
      DateTime? date;
      final withoutDates = line.replaceAllMapped(_dateInText, (m) {
        date ??= _tryParseDate(m.group(0)!);
        return ' ';
      });
      final amtMatch = _amountInText.firstMatch(withoutDates);
      final amt = amtMatch == null
          ? null
          : parseAmount(amtMatch.group(2) ?? amtMatch.group(3)!);
      if (amt == null || amt == Decimal.zero) {
        report._skip(lineNumber, _badAmount, line);
        continue;
      }
      report.rows.add(ParsedBankRow(
        rawId: _nextFallbackId(fallbackCounts, line),
        date: date ?? DateTime.now(),
        amount: amt,
        description: line,
        senderName: senderOf(line),
        isIncoming: amtMatch!.group(1) == null,
      ));
    }

    return report;
  }

  // Keep standalone Turkish IBAN columns available to the unit matcher. A
  // payer's account and a unit's virtual IBAN must remain distinct from names.
  static String _includeIbanColumns(String description, List<String> columns) {
    final ibans = <String>{
      for (final column in columns)
        if (_ibanColumn.hasMatch(column.trim()))
          column.trim(),
    };
    return [
      description,
      for (final iban in ibans)
        if (!description.toUpperCase().contains(iban.toUpperCase())) iban,
    ].where((part) => part.isNotEmpty).join(' ');
  }

  /// A bank reference such as `REF-AUD5-001` or `REF-XYZ-9`: one token of at
  /// least five characters containing both letters and digits, excluding short
  /// flat designations such as `B-102`.
  static final _referenceColumn = RegExp(
    r'^(?=.{5,}$)(?![A-Za-z]-?\d{1,3}$)(?!(?:daire|blok|aidat)[./_-]?\d+$)(?=.*[A-Za-z])(?=.*\d)[A-Za-z0-9./_-]+$',
    caseSensitive: false,
  );

  /// A delimited line without a header. Null when no column holds an amount.
  static ParsedBankRow? _parseUnlabelledColumns(
    List<String> cols,
    Map<String, int> fallbackCounts,
  ) {
    if (cols.length < 3) return null;
    DateTime? date;
    var rawDate = '';
    final decimals = <int>[];
    final integers = <int>[];
    for (var i = 0; i < cols.length; i++) {
      final parsed = _tryParseDate(cols[i]);
      if (parsed != null) {
        if (date == null) {
          date = parsed;
          rawDate = cols[i];
        }
      } else if (_tryParseSignedAmount(cols[i]) != null) {
        (RegExp(r'[.,₺]|TL|TRY').hasMatch(cols[i]) ? decimals : integers).add(i);
      }
    }
    // A bare integer is money only when it is the single candidate.
    final amountIndex = decimals.isNotEmpty
        ? decimals.first
        : (integers.length == 1 ? integers.first : null);
    if (amountIndex == null) return null;
    final amount = _tryParseSignedAmount(cols[amountIndex])!;

    var desc = '';
    var ref = '';
    for (var i = 0; i < cols.length; i++) {
      final col = cols[i];
      if (i == amountIndex || _tryParseDate(col) != null) continue;
      if (ref.isEmpty &&
          (col.length > 10 && RegExp(r'^\d+$').hasMatch(col) ||
              _referenceColumn.hasMatch(col) && !_ibanColumn.hasMatch(col))) {
        ref = col;
      } else if (!_ibanColumn.hasMatch(col) && col.length > desc.length) {
        desc = col;
      }
    }
    // A lone code-like column is the description, not a reference.
    if (desc.isEmpty && !RegExp(r'^\d+$').hasMatch(ref)) {
      desc = ref;
      ref = '';
    }
    if (desc.isEmpty) return null;
    final description = _includeIbanColumns(desc, cols);
    return ParsedBankRow(
      rawId: ref.isNotEmpty
          ? ref
          : _nextFallbackId(fallbackCounts, '$rawDate|${amount.abs()}|$desc'),
      date: date ?? DateTime.now(),
      amount: amount.abs(),
      description: description,
      senderName: senderOf(desc.replaceFirst(_leadingIban, '')),
      isIncoming: amount > Decimal.zero,
    );
  }

  /// Splits a CSV/TSV line; a quoted field may hold the delimiter and `""`.
  static List<String> _splitDelimited(String line, String delim) {
    final fields = <String>[];
    final field = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (quoted) {
        if (c != '"') {
          field.write(c);
        } else if (i + 1 < line.length && line[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (c == '"' && field.toString().trim().isEmpty) {
        quoted = true;
      } else if (c == delim) {
        fields.add(field.toString().trim());
        field.clear();
      } else {
        field.write(c);
      }
    }
    fields.add(field.toString().trim());
    return fields;
  }

  static String? _detectDelimiter(String raw) {
    // Delimiters inside quoted fields do not count.
    final line = raw.replaceAll(RegExp(r'"[^"]*"'), '""');
    if (line.contains('\t')) return '\t';
    if (line.contains(';')) return ';';
    if (line.contains(',') && line.split(',').length >= 3) return ',';
    return null;
  }

  static String _normalizeHeader(String raw) {
    return raw
        .replaceAll('"', '')
        .replaceAll('İ', 'i')
        .replaceAll('I', 'i')
        .trim()
        .toLowerCase()
        .replaceAll('ı', 'i')
        .replaceAll('ğ', 'g')
        .replaceAll('ü', 'u')
        .replaceAll('ş', 's')
        .replaceAll('ö', 'o')
        .replaceAll('ç', 'c');
  }

  static int? _findHeaderIndex(List<String> headers, List<String> candidates) {
    for (int i = 0; i < headers.length; i++) {
      if (candidates.contains(headers[i])) return i;
    }
    for (int i = 0; i < headers.length; i++) {
      for (final c in candidates) {
        if (headers[i].contains(c)) return i;
      }
    }
    return null;
  }

  static final _amountField = RegExp(
    r'^([+-])?\s*(?:₺\s*)?([+-])?\s*(\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d+(?:[.,]\d{1,2})?)\s*(?:₺|TL|TRY)?\s*(-)?$',
    caseSensitive: false,
  );

  /// A whole amount column, or null when it is not one non-zero amount.
  static Decimal? _tryParseSignedAmount(String raw) {
    final match = _amountField.firstMatch(raw.trim());
    if (match == null) return null;
    final value = parseAmount(match.group(3)!);
    if (value == null || value == Decimal.zero) return null;
    final negative =
        match.group(1) == '-' || match.group(2) == '-' || match.group(4) == '-';
    return negative ? -value : value;
  }

  /// Money inside free text: with kuruş, or a whole number followed by TL.
  /// Group 1 is a minus sign, groups 2 and 3 the number.
  static final _amountInText = RegExp(
    r'(?<![\w.,])(-)?₺?\s*(?<![0-9.,])(?:'
    r'((?:\d{1,3}(?:\.\d{3})+|\d+)[.,]\d{2}(?![\d]|[.,]\d))'
    r'|((?:\d{1,3}(?:\.\d{3})+|\d+)(?=\s*(?:TL\b|TRY\b|₺))))',
    caseSensitive: false,
  );

  static final _dateInText = RegExp(
    r'(?<![\d.,/])(?:\d{1,2}[./]\d{1,2}[./](?:\d{4}|\d{2})|\d{4}-\d{2}-\d{2})(?![\d/]|[.,]\d)',
  );

  static bool _impossibleDate(String line) =>
      _dateInText.allMatches(line).any((m) => _tryParseDate(m.group(0)!) == null);

  /// Null for a day that does not exist (31.02, month 13).
  static DateTime? _calendarDate(int year, int month, int day) {
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day ? date : null;
  }

  static String _isoDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static DateTime? _tryParseDate(String raw) {
    // A time of day after the date is allowed.
    final s = raw.trim().split(RegExp(r'[ T]')).first;
    final dmy = RegExp(r'^(\d{1,2})[./-](\d{1,2})[./-](\d{4}|\d{2})$').firstMatch(s);
    if (dmy != null) {
      final year = int.parse(dmy.group(3)!);
      return _calendarDate(
        year < 100 ? 2000 + year : year,
        int.parse(dmy.group(2)!),
        int.parse(dmy.group(1)!),
      );
    }
    final ymd = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
    if (ymd == null) return null;
    return _calendarDate(
      int.parse(ymd.group(1)!),
      int.parse(ymd.group(2)!),
      int.parse(ymd.group(3)!),
    );
  }

  static String _nextFallbackId(Map<String, int> counts, String seed) {
    final base = 'AUTO-${_stableHashHex(seed)}';
    final occurrence = (counts[base] ?? 0) + 1;
    counts[base] = occurrence;
    return occurrence == 1 ? base : '$base-$occurrence';
  }

  /// Deterministic 64-bit hex digest built from two 32-bit FNV-1a lanes so it
  /// behaves identically on Dart VM and Flutter Web (32-bit JS bitwise ops).
  static String _stableHashHex(String input) {
    final bytes = utf8.encode(input);
    int h1 = 0x811c9dc5;
    int h2 = 0x9e3779b9;
    for (final b in bytes) {
      h1 ^= b;
      h1 = _mul32(h1, 0x01000193);
      h2 ^= (b + 0x5a) & 0xff;
      h2 = _mul32(h2, 0x85ebca6b);
    }
    return h1.toRadixString(16).padLeft(8, '0') +
        h2.toRadixString(16).padLeft(8, '0');
  }

  static int _mul32(int a, int b) {
    final aLow = a & 0xffff;
    final aHigh = (a >>> 16) & 0xffff;
    final bLow = b & 0xffff;
    final bHigh = (b >>> 16) & 0xffff;
    final low = aLow * bLow;
    final mid = ((aLow * bHigh + aHigh * bLow) & 0xffff) << 16;
    return (low + mid) & 0xffffffff;
  }
}
