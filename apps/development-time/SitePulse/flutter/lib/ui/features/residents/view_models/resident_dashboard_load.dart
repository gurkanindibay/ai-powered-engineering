/// Tracks whether the resident home shows server data or only placeholders.
class ResidentDashboardLoad {
  /// Web start-up can stall the main thread for seconds; a shorter limit discards a
  /// good response and leaves the zero-balance placeholder, with nothing to retry it.
  static const Duration requestTimeout = Duration(seconds: 10);

  String? _loadedUnitId;

  /// True only after a server response; cached or placeholder values do not count.
  bool isLoaded(String unitId) => unitId.isNotEmpty && _loadedUnitId == unitId;

  void markLoaded(String unitId) => _loadedUnitId = unitId;

  void reset() => _loadedUnitId = null;
}
