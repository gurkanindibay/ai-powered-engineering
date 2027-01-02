import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';

/// Snapshot built from `/statement` when `/dashboard` is unavailable for a
/// moved-out occupant who still owes money on a past unit.
class HistoricalDashboardFallback {
  const HistoricalDashboardFallback({
    required this.unit,
    required this.dues,
    required this.transactions,
  });

  final ApartmentUnit unit;
  final List<DuesLiability> dues;
  final List<AccountTransactionItem> transactions;
}

/// Tracks whether the server has answered the resident home's dashboard request.
class ResidentDashboardLoad {
  /// Web start-up can stall the main thread for seconds; a shorter limit discards a
  /// good response and leaves the zero-balance placeholder, with nothing to retry it.
  static const Duration requestTimeout = Duration(seconds: 10);

  String? _answeredUnitId;

  String? _householdUnitId;
  bool? _householdActive;
  int _householdRequest = 0;

  bool? householdIsActive(String unitId) =>
      unitId.isNotEmpty && _householdUnitId == unitId ? _householdActive : null;

  bool hasActiveHousehold(String unitId) => householdIsActive(unitId) == true;

  bool canInvite(String unitId, bool permitted) =>
      permitted && !isHistoricalUnit && hasActiveHousehold(unitId);

  int beginHouseholdRefresh(String unitId, void Function() notify) {
    if (householdIsActive(unitId) != null) scheduleMicrotask(notify);
    return beginHouseholdRequest();
  }

  void recordHouseholdResponse(String unitId, Map<String, dynamic> data, int request) {
    final active = data['has_active_household'];
    recordHousehold(unitId, active is bool ? active : null, request);
  }

  /// Only a successful live response may authorize an invitation.
  int beginHouseholdRequest() {
    clearHousehold();
    return _householdRequest;
  }

  void recordHousehold(String unitId, bool? active, int request) {
    if (request == _householdRequest) {
      _householdUnitId = unitId;
      _householdActive = active;
    }
  }

  void clearHousehold() {
    _householdRequest++;
    _householdUnitId = null;
    _householdActive = null;
  }

  /// True once a flat was shown or picked: from then on only the resident switches.
  bool _openingFlatSettled = false;

  /// True when the active unit is a past unit loaded via historical statement
  /// access because the resident has open debt after moving out (#2173).
  bool isHistoricalUnit = false;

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
    isHistoricalUnit = false;
  }

  void reset() {
    _answeredUnitId = null;
    clearHousehold();
    _openingFlatSettled = false;
    isHistoricalUnit = false;
    myUnits = const [];
  }

  /// Builds a home-screen view from a historical [statement] when `/dashboard`
  /// returns 404 for a moved-out occupant. Returns null if the resident has no
  /// open debt, receipt, or held advance on the unit.
  HistoricalDashboardFallback? buildHistoricalFallback(
    ApartmentUnit currentUnit,
    ResidentStatement statement,
  ) {
    final hasAnyHistory = statement.debtors.any(
          (d) =>
              d.openItems.isNotEmpty ||
              d.totalOutstanding > Decimal.zero ||
              d.heldAdvanceBalance > Decimal.zero,
        ) ||
        statement.receipts.isNotEmpty ||
        statement.advancePayouts.isNotEmpty;
    if (!hasAnyHistory) return null;

    final hasStructuredBlock =
        statement.block != null && statement.block!.trim().isNotEmpty;
    final hasStructuredUnitNo = statement.unitNumber != null;
    final RegExpMatch? fallbackMatch =
        (!hasStructuredBlock || !hasStructuredUnitNo)
            ? RegExp(r'^(.*) D:(\d+)$').firstMatch(statement.unitLabel.trim())
            : null;
    final resolvedBlock =
        hasStructuredBlock ? statement.block!.trim() : fallbackMatch?.group(1);
    final resolvedUnitNo = hasStructuredUnitNo
        ? statement.unitNumber
        : (fallbackMatch == null
            ? null
            : int.tryParse(fallbackMatch.group(2)!));
    final updatedUnit = currentUnit.copyWith(
      id: statement.unitId.isNotEmpty ? statement.unitId : currentUnit.id,
      block: resolvedBlock,
      unitNo: resolvedUnitNo,
      virtualIban: '',
      advancePayment: Decimal.zero,
      jointlyLiableTotal: Decimal.zero,
    );

    final dues = <DuesLiability>[];
    final transactions = <AccountTransactionItem>[];
    for (final debtor in statement.debtors) {
      final debtorType = debtor.debtorType == 'TENANT'
          ? DebtorType.tenant
          : DebtorType.owner;
      for (final item in debtor.openItems) {
        final dueDate = item.dueDate ?? DateTime.now();
        dues.add(
          DuesLiability(
            id: item.dueId,
            unitId: updatedUnit.id,
            period: item.period,
            periodStatus: item.periodStatus,
            principalAmount: item.principalOutstanding,
            delayPenalty: item.penaltyOutstanding,
            totalAmount: item.totalOutstanding,
            dueDate: dueDate,
            daysOverdue: item.daysOverdue,
            status: item.daysOverdue > 0
                ? DebtStatus.overdue
                : DebtStatus.pending,
            debtorType: debtorType,
          ),
        );
        transactions.add(
          AccountTransactionItem(
            id: item.dueId,
            title: item.expenseType == 'CAPITAL_DUES'
                ? item.period
                : '${item.period} Aidatı',
            subtitle: item.daysOverdue > 0
                ? '${item.daysOverdue} gün gecikme'
                : 'Ödeme bekliyor',
            amount: item.totalOutstanding,
            date: DateFormat('dd.MM.yyyy').format(dueDate),
            isCredit: false,
          ),
        );
      }
    }
    for (final receipt in statement.receipts) {
      if (receipt.reversed) continue;
      final formattedDate = receipt.issuedAt == null
          ? '-'
          : DateFormat('dd.MM.yyyy').format(receipt.issuedAt!);
      final periods = receipt.periods.join(', ');
      transactions.add(
        AccountTransactionItem(
          id: receipt.receiptNumber,
          title: receipt.isAdvanceOffset
              ? 'Avans ile Aidat Tahsili'
              : 'Onaylı Ödeme Makbuzu',
          subtitle: periods.isNotEmpty ? periods : receipt.receiptNumber,
          amount: receipt.totalAmount,
          date: formattedDate,
          isCredit: true,
          isAdvanceOffset: receipt.isAdvanceOffset,
          receiptNumber: receipt.isAdvanceOffset ? null : receipt.receiptNumber,
        ),
      );
    }

    isHistoricalUnit = true;
    return HistoricalDashboardFallback(
      unit: updatedUnit,
      dues: dues,
      transactions: transactions,
    );
  }

  /// Loads `/statement` when `/dashboard` is unavailable for a former occupant.
  /// Loads the historical statement and distinguishes a refusal from a transient failure.
  Future<({HistoricalDashboardFallback? fallback, bool definitive})>
      loadHistoricalDashboard(
    ApartmentUnit unit,
    Future<(int, List<int>)> Function(String) request,
  ) async {
    var definitive = false;
    final fallback = await fetchHistoricalFallback(unit, (id) async {
      final response = await request(id);
      if (response.$1 == 403 || response.$1 == 404) {
        definitive = true;
      }
      if (response.$1 != 200) return null;
      final data = jsonDecode(utf8.decode(response.$2)) as Map<String, dynamic>;
      definitive = true;
      return data;
    });
    return (fallback: fallback, definitive: definitive);
  }

  /// Resolves the display state for a historical statement or a definitive refusal.
  ({ApartmentUnit unit, UserSession session, List<DuesLiability> dues,
    List<AccountTransactionItem> transactions})? historicalUpdate(
    ({HistoricalDashboardFallback? fallback, bool definitive}) result,
    UserSession session, {
    required bool testMode,
  }) {
    final fallback = result.fallback;
    if (fallback == null && (!result.definitive || testMode)) return null;
    final unit = fallback?.unit ?? ApartmentUnit.empty;
    final updateName = fallback != null &&
        (session.role == UserRole.homeOwner || session.role == UserRole.homeResident) &&
        unit.displayLabel.isNotEmpty;
    return (
      unit: unit,
      session: updateName ? session.copyWith(unitName: unit.displayLabel) : session,
      dues: fallback?.dues ?? <DuesLiability>[],
      transactions: fallback?.transactions ?? <AccountTransactionItem>[],
    );
  }

  Future<HistoricalDashboardFallback?> fetchHistoricalFallback(
    ApartmentUnit currentUnit,
    Future<Map<String, dynamic>?> Function(String unitId) fetchStatementJson,
  ) async {
    try {
      final json = await fetchStatementJson(currentUnit.id);
      if (json == null) return null;
      return buildHistoricalFallback(currentUnit, ResidentStatement.fromJson(json));
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Failed to load historical statement fallback',
        tag: 'ResidentDashboard',
        context: {
          'unit_id': currentUnit.id,
          'error_type': error.runtimeType.toString(),
        },
        stackTrace: stackTrace,
      );
      return null;
    }
  }
}
