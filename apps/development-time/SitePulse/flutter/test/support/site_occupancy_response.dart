import 'dart:convert';

import 'package:http/http.dart' as http;

/// Returns the site calendar for a mocked occupancy-state request.
http.Response siteOccupancyResponse({DateTime? today}) => http.Response(
  jsonEncode({'today': (today ?? DateTime.now()).toIso8601String()}),
  200,
  headers: {'content-type': 'application/json'},
);
