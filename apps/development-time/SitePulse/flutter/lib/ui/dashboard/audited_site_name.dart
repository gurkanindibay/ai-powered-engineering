import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_data/logging/app_logger.dart';

/// The auditor owns no unit, so the site's name comes from their profiles.
Future<String?> auditedSiteName(String siteId) async {
  try {
    final profiles = await RepositoryRegistry.professionals().profiles();
    for (final profile in profiles) {
      if (profile.siteId == siteId && profile.siteName.isNotEmpty) return profile.siteName;
    }
  } catch (error, stackTrace) {
    AppLogger.warn(
      'Audited site name could not be loaded',
      tag: 'Auth',
      error: error,
      stackTrace: stackTrace,
    );
  }
  return null;
}
