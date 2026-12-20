/// A server-generated audit export, ready to be saved or shared.
class AuditExportFile {
  final String filename;
  final String mimeType;
  final String content;

  const AuditExportFile({
    required this.filename,
    required this.mimeType,
    required this.content,
  });
}
