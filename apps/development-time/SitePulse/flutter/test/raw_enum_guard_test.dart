import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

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
}
