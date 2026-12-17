import 'package:http/http.dart' as http;

/// Creates the default HTTP client for non-web targets.
http.Client createHttpClient() => http.Client();
