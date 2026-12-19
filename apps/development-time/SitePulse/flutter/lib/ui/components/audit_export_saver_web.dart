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
    ..download = file.filename;
  anchor.click();
  web.URL.revokeObjectURL(url);
}
