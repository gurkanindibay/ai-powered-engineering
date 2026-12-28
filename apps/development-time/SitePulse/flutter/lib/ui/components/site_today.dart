import 'package:sitepulse_data/logging/app_logger.dart';

import '../../repository_registry.dart';

/// The server's date for the managed site; null when it cannot be read.
///
/// Forms start from the device date and switch to this once it arrives.
Future<DateTime?> loadSiteToday() async {
  final repository = RepositoryRegistry.managementTermsOrNull();
  if (repository == null) return null;
  try {
    return DateTime.tryParse((await repository.overview()).siteToday ?? '');
  } catch (error) {
    AppLogger.warn('Site date unavailable', error: error);
    return null;
  }
}
