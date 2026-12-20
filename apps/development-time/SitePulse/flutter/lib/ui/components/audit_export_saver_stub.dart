import 'dart:convert';

import 'package:share_plus/share_plus.dart';
import 'package:sitepulse_domain/domain/models/audit_export_file.dart';

/// Opens the system share sheet with the export as a file.
Future<void> saveAuditExport(AuditExportFile file) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile.fromData(
          utf8.encode(file.content),
          mimeType: file.mimeType,
          name: file.filename,
        ),
      ],
      fileNameOverrides: [file.filename],
      subject: file.filename,
    ),
  );
}
