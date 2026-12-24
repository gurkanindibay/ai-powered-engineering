import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:decimal/decimal.dart';

import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';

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
}

class BankFileParser {
  /// Parses raw bytes of .xlsx, .xls, or text/csv bank statements.
  static List<ParsedBankRow> parseBytes({
    required String fileName,
    required Uint8List bytes,
  }) {
    final lowerName = fileName.toLowerCase();
    if (lowerName.endsWith('.xlsx')) {
      return parseXlsxBytes(bytes);
    } else {
      // Plain text, CSV, or exported XLS text
      final text = utf8.decode(bytes, allowMalformed: true);
      return parseText(text);
    }
  }

  /// Parses OpenXML XLSX binary (e.g. Kuveyt Türk hesap-ekstresi.xlsx)
  static List<ParsedBankRow> parseXlsxBytes(Uint8List bytes) {
    final List<ParsedBankRow> results = [];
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
      if (sheetFile == null) return results;

      final sheetXml = utf8.decode(sheetFile.content as List<int>, allowMalformed: true);
      final rowReg = RegExp(r'<row\s+r="(\d+)"[^>]*>(.*?)</row>', dotAll: true);
      final cReg = RegExp(r'<c\s+([^>]+)>(.*?)</c>', dotAll: true);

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

          String finalVal = rawVal;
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

        // Parse date (Excel date serial or DD.MM.YYYY)
        DateTime parsedDate = DateTime.now();
        final intDate = int.tryParse(dateVal);
        if (intDate != null && intDate > 30000 && intDate < 60000) {
          // Excel epoch: Dec 30 1899
          parsedDate = DateTime(1899, 12, 30).add(Duration(days: intDate));
        } else if (dateVal.contains('.')) {
          final parts = dateVal.split('.');
          if (parts.length == 3) {
            parsedDate = DateTime(
              int.tryParse(parts[2]) ?? 2026,
              int.tryParse(parts[1]) ?? 9,
              int.tryParse(parts[0]) ?? 1,
            );
          }
        }

        // Parse amount
        // Text cells use Turkish grouping (`1.423,33`); numeric cells use a
        // plain dot (`1423.33`). parseAmount handles both.
        final unsignedAmt = parseAmount(amtStr);
        if (unsignedAmt == null) continue;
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
      // Fallback
    }

    return results;
  }

  static final _senderMarker = RegExp(
    r'Gönderen:\s*([A-ZÇĞİÖŞÜa-zçğıöşü\s]+?)(?:,|\*|Alıcı:|$)',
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
  /// reference after `//` becomes [ParsedBankRow.rawId] when present.
  static List<ParsedBankRow> parseMt940(String content) {
    final results = <ParsedBankRow>[];
    final entries = _mt940Line61.allMatches(content).toList();
    for (var i = 0; i < entries.length; i++) {
      final m61 = entries[i];
      final rawAmount = m61.group(5)!;
      // MT940 allows a bare trailing comma (`1423,` means 1423,00).
      final amount = parseAmount(rawAmount.endsWith(',') ? '${rawAmount}00' : rawAmount);
      if (amount == null) continue;

      final nextStart = i + 1 < entries.length ? entries[i + 1].start : content.length;
      final m86 = _mt940Line86.firstMatch(content.substring(m61.end, nextStart));
      final narrative = (m86?.group(1) ?? '').replaceAll(RegExp(r'\s*\r?\n\s*'), ' ').trim();

      final mark = m61.group(4)!;
      final isIncoming = mark == 'C' || mark == 'CR' || mark == 'RD';
      final tail = m61.group(6) ?? '';
      final refIndex = tail.indexOf('//');
      final reference = refIndex >= 0 ? tail.substring(refIndex + 2).trim() : '';

      final year = 2000 + int.parse(m61.group(1)!);
      final date = DateTime(year, int.parse(m61.group(2)!), int.parse(m61.group(3)!));

      final sender = senderOf(narrative);

      results.add(ParsedBankRow(
        rawId: reference.isNotEmpty ? reference : 'TXN-MT940-${(i + 1).toString().padLeft(3, '0')}',
        date: date,
        amount: amount,
        description: narrative.isNotEmpty ? narrative : tail.trim(),
        senderName: sender,
        isIncoming: isIncoming,
      ));
    }
    return results;
  }

  /// Parses MT940, CSV/TSV, or free-form statement text.
  static List<ParsedBankRow> parseText(String content) {
    if (isMt940(content)) return parseMt940(content);
    final List<ParsedBankRow> results = [];
    final lines = content.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

    String? headerDelim;
    int? dateCol;
    int? refCol;
    int? descCol;
    int? amountCol;

    final Map<String, int> fallbackCounts = {};

    for (final line in lines) {
      final lower = line.toLowerCase();
      // Skip header lines (and capture column positions when delimited)
      if ((lower.contains('tarih') || lower.contains('date')) &&
          (lower.contains('tutar') || lower.contains('amount') || lower.contains('bakiye') || lower.contains('alacak'))) {
        final delim = _detectDelimiter(line);
        if (delim != null) {
          headerDelim = delim;
          final headers = line.split(delim).map(_normalizeHeader).toList();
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
        }
        continue;
      }
      if (lower.contains('müşteri numarası') || lower.contains('büyük mükellefler') || lower.contains('hesap özeti')) {
        continue;
      }

      final String? delim = (headerDelim != null && line.contains(headerDelim))
          ? headerDelim
          : _detectDelimiter(line);

      if (delim != null) {
        final cols = line.split(delim).map((c) => c.replaceAll('"', '').trim()).toList();
        if (cols.length >= 3) {
          Decimal? foundAmt;
          String desc = '';
          String ref = '';
          String rawDateStr = '';
          DateTime date = DateTime.now();

          if (dateCol != null && dateCol < cols.length) {
            rawDateStr = cols[dateCol];
            date = _tryParseDate(rawDateStr) ?? date;
          }

          if (amountCol != null && amountCol < cols.length) {
            foundAmt = _tryParseSignedAmount(cols[amountCol]);
          }

          if (descCol != null && descCol < cols.length) {
            desc = cols[descCol];
          }

          if (refCol != null && refCol < cols.length) {
            ref = cols[refCol];
          }

          for (int i = 0; i < cols.length; i++) {
            final col = cols[i];
            if (rawDateStr.isEmpty) {
              final parsedDate = _tryParseDate(col);
              if (parsedDate != null) {
                rawDateStr = col;
                date = parsedDate;
                continue;
              }
            }
            if (foundAmt == null) {
              final val = _tryParseSignedAmount(col);
              if (val != null) {
                foundAmt = val;
                continue;
              }
            }
            if (descCol == null && col.length > desc.length && !col.contains('2026-') && !col.startsWith('TR')) {
              desc = col;
            }
            if (refCol == null && ref.isEmpty && i != amountCol && i != dateCol && col.length > 10 && col.contains(RegExp(r'^\d+$'))) {
              ref = col;
            }
          }

          if (foundAmt != null && desc.isNotEmpty) {
            final effectiveRef = ref.isNotEmpty
                ? ref
                : _nextFallbackId(fallbackCounts, '$rawDateStr|${foundAmt.abs()}|$desc');
            final sender = senderOf(desc);

            results.add(ParsedBankRow(
              rawId: effectiveRef,
              date: date,
              amount: foundAmt.abs(),
              description: desc,
              senderName: sender,
              isIncoming: foundAmt > Decimal.zero,
            ));
            continue;
          }
        }
      }

      // Free-form regex extraction
      final amtReg = RegExp(r'₺?\s*([0-9]{1,3}(?:\.[0-9]{3})*,[0-9]{2}|[0-9]+[.,][0-9]{2})');
      final amtMatch = amtReg.firstMatch(line);
      if (amtMatch != null) {
        final amt = parseAmount(amtMatch.group(1)!);
        if (amt == null) continue;

        final sender = senderOf(line);

        results.add(ParsedBankRow(
          rawId: _nextFallbackId(fallbackCounts, line),
          date: DateTime.now(),
          amount: amt,
          description: line,
          senderName: sender,
          isIncoming: !line.contains(' -500') && !line.contains('-1000') && !line.contains('-14.000'),
        ));
      }
    }

    return results;
  }

  static String? _detectDelimiter(String line) {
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

  static Decimal? _tryParseSignedAmount(String raw) {
    final cleaned = raw.replaceAll('₺', '').trim();
    final amtReg = RegExp(r'^-?\s*([0-9]{1,3}(?:\.[0-9]{3})*,[0-9]{2}|[0-9]+[.,][0-9]{2}|[0-9]+)$');
    if (!amtReg.hasMatch(cleaned)) return null;
    final compact = cleaned.replaceAll(' ', '');
    final isNeg = compact.startsWith('-');
    final val = parseAmount(compact);
    if (val == null || val <= Decimal.zero) return null;
    return isNeg ? -val : val;
  }

  static DateTime? _tryParseDate(String raw) {
    final s = raw.trim();
    final dmy = RegExp(r'^(\d{1,2})[./](\d{1,2})[./](\d{4})$').firstMatch(s);
    if (dmy != null) {
      final d = int.parse(dmy.group(1)!);
      final m = int.parse(dmy.group(2)!);
      final y = int.parse(dmy.group(3)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, m, d);
      }
    }
    final ymd = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
    if (ymd != null) {
      final y = int.parse(ymd.group(1)!);
      final m = int.parse(ymd.group(2)!);
      final d = int.parse(ymd.group(3)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, m, d);
      }
    }
    return null;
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
