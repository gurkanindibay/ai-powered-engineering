import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// Tracks whether the server has answered the resident home's dashboard request.
class ResidentDashboardLoad {
  /// Web start-up can stall the main thread for seconds; a shorter limit discards a
  /// good response and leaves the zero-balance placeholder, with nothing to retry it.
  static const Duration requestTimeout = Duration(seconds: 10);

  String? _answeredUnitId;

  /// True once a flat was shown or picked: from then on only the resident switches.
  bool _openingFlatSettled = false;

  /// The flat to open instead of [shownUnitId]: the one with the oldest open debt,
  /// or null to stay. Answers once per session, so it never overrides a choice.
  MyUnit? takeOpeningFlat(String shownUnitId, List<MyUnit> flats) {
    if (_openingFlatSettled) return null;
    _openingFlatSettled = true;
    MyUnit? oldest;
    for (final flat in flats) {
      final due = flat.oldestDueDate;
      if (due == null || flat.outstanding <= Decimal.zero) continue;
      final best = oldest?.oldestDueDate;
      if (best == null ||
          due.isBefore(best) ||
          (due == best && flat.unitId == shownUnitId)) {
        oldest = flat;
      }
    }
    return oldest?.unitId == shownUnitId ? null : oldest;
  }

  /// Signs an owner of several flats in on the one with the oldest open debt.
  /// False when nothing changed, also when that flat could not be loaded.
  Future<bool> openIndebtedFlat(
    List<MyUnit> flats,
    ApartmentUnit Function() shown,
    void Function(ApartmentUnit) show,
    Future<void> Function(String unitId) load,
  ) async {
    final signedInOn = shown();
    final flat = takeOpeningFlat(signedInOn.id, flats);
    if (flat == null) return false;
    show(signedInOn.viewing(flat));
    await load(flat.unitId);
    if (shown().id != flat.unitId || isAnswered(flat.unitId)) return true;
    show(signedInOn);
    return false;
  }

  /// The resident's flats, when there is more than one (#1711).
  List<MyUnit> myUnits = const [];

  /// True once the answer is final: data, or a refusal. Every 4xx is a refusal,
  /// such as 401, 403, or the 404 a former tenant gets. A server error or a timeout
  /// does not count, nor do cached values. A later fetch for the same unit (after a
  /// payment, say) leaves this true until [reset].
  bool isAnswered(String unitId) =>
      unitId.isNotEmpty && _answeredUnitId == unitId;

  void markAnswered(String unitId) {
    _answeredUnitId = unitId;
    _openingFlatSettled = true;
  }

  /// Before a flat switch, so an earlier answer cannot hide a failed reload.
  void markUnanswered() {
    _answeredUnitId = null;
    _openingFlatSettled = true;
  }

  void reset() {
    _answeredUnitId = null;
    _openingFlatSettled = false;
    myUnits = const [];
  }
}
