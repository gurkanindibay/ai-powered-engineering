import 'package:sitepulse_data/logging/app_logger.dart';

import '../../repository_registry.dart';

const _freshFor = Duration(minutes: 5);
({Object source, DateTime date, DateTime readAt})? _cache;

/// The site date read in the last few minutes of this device day, if any.
DateTime? cachedSiteToday() {
  final cache = _cache;
  if (cache == null) return null;
  final now = DateTime.now();
  final stale =
      cache.source != RepositoryRegistry.managementTermsSource ||
      now.day != cache.readAt.day ||
      now.difference(cache.readAt) > _freshFor;
  return stale ? null : cache.date;
}

/// The server's date for the managed site; null when it cannot be read.
///
/// Forms start from the device date and switch to this once it arrives.
Future<DateTime?> loadSiteToday() async {
  final cached = cachedSiteToday();
  if (cached != null) return cached;
  final source = RepositoryRegistry.managementTermsSource;
  final repository = RepositoryRegistry.managementTermsOrNull();
  if (source == null || repository == null) return null;
  try {
    final date = DateTime.tryParse(
      (await repository.overview()).siteToday ?? '',
    );
    if (date != null) {
      _cache = (source: source, date: date, readAt: DateTime.now());
    }
    return date;
  } catch (error) {
    AppLogger.warn('Site date unavailable', error: error);
    return null;
  }
}
