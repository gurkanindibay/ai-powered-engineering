import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

/// Creates a browser HTTP client with `withCredentials = true` so HttpOnly
/// refresh cookies are sent and persisted across origins when CORS allows it.
http.Client createHttpClient() => BrowserClient()..withCredentials = true;
