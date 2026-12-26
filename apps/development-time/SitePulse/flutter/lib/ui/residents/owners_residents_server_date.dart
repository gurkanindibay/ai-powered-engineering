part of 'owners_residents_module_page.dart';

/// Read-only date field shown until the server's "today" has loaded.
Widget _serverDatePlaceholder({
  required bool loading,
  required String label,
  required String? error,
}) => InputDecorator(
  decoration: InputDecoration(
    labelText: label,
    errorText: error,
    errorMaxLines: 3,
  ),
  child: Text(loading ? 'Sunucu tarihi yükleniyor…' : 'Sunucunun bugünü'),
);
