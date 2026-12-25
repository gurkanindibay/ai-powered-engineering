import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// Tracks whether the server has answered the resident home's dashboard request.
class ResidentDashboardLoad {
  /// Web start-up can stall the main thread for seconds; a shorter limit discards a
  /// good response and leaves the zero-balance placeholder, with nothing to retry it.
  static const Duration requestTimeout = Duration(seconds: 10);

  String? _answeredUnitId;

  /// The resident's flats, when there is more than one (#1711).
  List<MyUnit> myUnits = const [];

  /// True once the answer is final: data, or a refusal. Every 4xx is a refusal,
  /// such as 401, 403, or the 404 a former tenant gets. A server error or a timeout
  /// does not count, nor do cached values. A later fetch for the same unit (after a
  /// payment, say) leaves this true until [reset].
  bool isAnswered(String unitId) =>
      unitId.isNotEmpty && _answeredUnitId == unitId;

  void markAnswered(String unitId) => _answeredUnitId = unitId;

  /// Before a flat switch, so an earlier answer cannot hide a failed reload.
  void markUnanswered() => _answeredUnitId = null;

  void reset() {
    _answeredUnitId = null;
    myUnits = const [];
  }
}
