import 'package:sitepulse_domain/domain/models/audit_export_file.dart';

import 'audit_export_saver_stub.dart'
    if (dart.library.js_interop) 'audit_export_saver_web.dart'
    as platform;

/// Delivers a generated audit export to the user: a browser download on the
/// web, the system share sheet on mobile and desktop.
typedef AuditExportSaver = Future<void> Function(AuditExportFile file);

Future<void> saveAuditExport(AuditExportFile file) =>
    platform.saveAuditExport(file);
