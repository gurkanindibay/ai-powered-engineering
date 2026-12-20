import 'dart:convert';
import 'dart:js_interop';

import 'package:sitepulse_domain/domain/models/audit_export_file.dart';
import 'package:web/web.dart' as web;

/// Downloads the export through a temporary object URL.
Future<void> saveAuditExport(AuditExportFile file) async {
  final blob = web.Blob(
    [utf8.encode(file.content).toJS].toJS,
    web.BlobPropertyBag(type: '${file.mimeType};charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = file.filename
    ..style.display = 'none';
  // Attached while clicking, and revoked later: some browsers cancel the
  // download when the object URL disappears in the same task.
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  await Future<void>.delayed(const Duration(seconds: 10));
  web.URL.revokeObjectURL(url);
}
