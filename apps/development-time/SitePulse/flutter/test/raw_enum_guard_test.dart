import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/l10n/app_strings.dart';

/// Guard for Turkish screens: a status badge must go through a label mapper,
/// never show a server code as it arrived.
void main() {
  test('when a status badge is built then it does not print a raw code', () {
    final raw = RegExp(
      r'SpStatusBadge\(\s*(key: [^,]+,\s*)?label: '
      r'[\w!?.]+\.(status|outcome|tier)\b\s*[,)]',
    );
    final offenders = [
      for (final file in Directory('lib/ui').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (raw.hasMatch(file.readAsStringSync())) file.path,
    ];

    expect(offenders, isEmpty);
  });

  test('when an error reaches the screen then it is not printed raw', () {
    final raw = RegExp(
      r'(Toast\.\w+\(\s*[\w.]+,\s*|message: (\w+\.)?|_error = )'
      r'(e|err|error)(\.toString\(\)|\.message)'
      r"|(hata\w*|edilemedi|alınamadı): \$\{?(e|err|error)\}?'",
    );
    final offenders = [
      for (final file in Directory('lib/ui').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final line in file.readAsLinesSync())
            if (raw.hasMatch(line) &&
                !line.contains(RegExp(r'debugPrint|AppLogger')))
              '${file.path}: ${line.trim()}',
    ];

    expect(offenders, isEmpty);
  });

  test('when a server message is unknown then Turkish words are shown', () {
    for (final raw in [
      'duplicate key value violates unique constraint',
      'Exception: Capital project not found',
    ]) {
      expect(
        AppStrings.localizeBackendMessage(raw),
        AppStrings.unknownErrorMessage,
      );
      expect(
        AppStrings.localizedErrorMessage('SOME_CODE', fallback: raw),
        AppStrings.unknownErrorMessage,
      );
    }
    expect(
      AppStrings.localizedErrorMessage('NOT_FOUND', fallback: 'no such row'),
      'İstenen kayıt veya kaynak bulunamadı.',
    );
    expect(
      AppStrings.localizeBackendMessage('Toplam ödeme işlendi.'),
      'Toplam ödeme işlendi.',
    );
  });
}
