/// Tracks whether the server has answered the resident home's dashboard request.
class ResidentDashboardLoad {
  /// Web start-up can stall the main thread for seconds; a shorter limit discards a
  /// good response and leaves the zero-balance placeholder, with nothing to retry it.
  static const Duration requestTimeout = Duration(seconds: 10);

  String? _answeredUnitId;

  /// True once the answer is final: data, or a refusal (a former tenant gets 404).
  /// A server error or a timeout does not count, nor do cached values.
  bool isAnswered(String unitId) =>
      unitId.isNotEmpty && _answeredUnitId == unitId;

  void markAnswered(String unitId) => _answeredUnitId = unitId;

  void reset() => _answeredUnitId = null;
}
