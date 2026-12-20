// Browser-backed preferences and connectivity on web, dart:io file-backed
// persistence and network probes on mobile/desktop, and in-memory fallbacks
// elsewhere.
export 'platform_env_stub.dart'
    if (dart.library.io) 'platform_env_io.dart'
    if (dart.library.html) 'platform_env_web.dart';
