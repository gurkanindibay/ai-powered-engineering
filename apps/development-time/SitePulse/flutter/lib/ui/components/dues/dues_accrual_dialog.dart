import 'package:sitepulse/l10n/handoff_strings.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/opening_balance_repository.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../domain/logging/app_logger.dart';
import '../site_today.dart';
import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../dashboard/dashboard_controller.dart';
import '../../design_system/sp_feedback.dart';
import '../sp_dialog_pages.dart';

const List<String> _turkishMonthNames = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];

String _formatTurkishMonth(DateTime date) =>
    '${_turkishMonthNames[date.month - 1]} ${date.year}';

DateTime _parseTurkishMonth(String period) {
  final parts = period.split(' ');
  final monthIndex = _turkishMonthNames.indexOf(parts.first);
  final year = parts.length > 1 ? int.tryParse(parts.last) : null;
  if (monthIndex < 0 || year == null) return DateTime.now();
  return DateTime(year, monthIndex + 1);
}

/// Whether [unit] will be billed during bulk monthly accrual.
///
/// Mirrors the backend accrual eligibility rule in
/// `dues_accrual_service::primary_debtor` as filtered by
/// `accrue_monthly_dues` (`backend/src/handlers/dues.rs`) and `scheduler.rs`:
/// a unit needs an owner, or (when `prorationEnabled` is false) an occupying
/// tenant.
bool isUnitChargeable(HomeOwnerItem unit, {bool prorationEnabled = false}) {
  final hasOwner =
      unit.ownerPersonId != null || unit.ownerFullName.trim().isNotEmpty;
  if (hasOwner) return true;
  if (prorationEnabled) return false;
  return unit.tenantPersonId != null ||
      (unit.tenantFullName ?? '').trim().isNotEmpty ||
      unit.occupancy == OccupancyStatus.tenantOccupied;
}

String _blockKey(String block) => block
    .toUpperCase()
    .replaceAll('BLOK', '')
    .replaceAll(RegExp(r'[^A-Z0-9]'), '')
    .trim();

/// Unit counts per tariff, and how many units [period] still has to accrue.
String accrualTariffSummary(
  List<HomeOwnerItem> units,
  List<HouseTypeTariff> houseTypes,
  DuesPeriodItem? period, {
  bool prorationEnabled = false,
  List<FlatPaymentStatus> monthFlats = const [],
}) {
  // A second run of a month adds only the flats it has not billed yet.
  final billed = {
    for (final flat in monthFlats)
      if (flat.billedAmount > Decimal.zero)
        (_blockKey(flat.block), flat.unitNo),
  };
  final partial = period != null && period.accruedUnitsCount > 0;
  final chargeableUnits = units
      .where(
        (unit) =>
            isUnitChargeable(unit, prorationEnabled: prorationEnabled) &&
            !billed.contains((_blockKey(unit.block), unit.unitNo)),
      )
      .toList();
  final counts = <(String, Decimal), int>{};
  var overrideCount = 0;
  var untariffedCount = 0;
  for (final unit in chargeableUnits) {
    final type = houseTypes
        .where((t) => t.typeName.toLowerCase() == unit.houseType?.toLowerCase())
        .firstOrNull;
    if (type != null &&
        unit.monthlyDues > Decimal.zero &&
        unit.monthlyDues != type.duesAmount) {
      overrideCount++;
    }
    final effectiveAmount = unit.monthlyDues > Decimal.zero
        ? unit.monthlyDues
        : (type?.duesAmount ?? Decimal.zero);
    if (effectiveAmount <= Decimal.zero) {
      untariffedCount++;
      continue;
    }
    final key = (type?.typeName ?? 'Tipsiz daire', effectiveAmount);
    counts[key] = (counts[key] ?? 0) + 1;
  }
  final total = counts.entries.fold(
    Decimal.zero,
    (sum, e) => sum + e.key.$2 * Decimal.fromInt(e.value),
  );
  final remaining = period == null
      ? 0
      : period.totalUnitsCount - period.accruedUnitsCount;
  return [
    if (counts.isEmpty && untariffedCount == 0)
      'Tarifeler daire tipine göre uygulanır.',
    for (final entry in counts.entries)
      '${entry.key.$1}: ${formatTry(entry.key.$2)} × ${entry.value} daire',
    // Without the month's flats the billed ones cannot be left out of a total.
    if (counts.isNotEmpty && !(partial && billed.isEmpty))
      'Tahmini toplam: ${formatTry(total)}',
    if (untariffedCount > 0)
      '$untariffedCount dairede tarife tanımlı değil; tahakkukta atlanacak.',
    if (overrideCount > 0)
      '$overrideCount dairede tipe göre özel aidat tutarı tanımlı.',
    if (remaining > 0 && period!.accruedUnitsCount > 0)
      'Tahakkuk edilmemiş: $remaining / ${period.totalUnitsCount} daire',
    'Yürürlükte işletme projesi varsa tutarlar projedeki paylardan hesaplanır.',
  ].join('\n');
}

/// Names the flats the server does not charge: those with no registered owner or
/// resident, or with [prorationEnabled] those with no titled owner. Null when
/// every flat has someone to bill.
String? accrualOwnerlessWarning(
  List<FlatPaymentStatus> flats, {
  bool prorationEnabled = false,
}) {
  final names = [
    for (final flat in flats)
      if (!flat.hasOwner &&
          (prorationEnabled || flat.residentName.trim().isEmpty))
        unitLabel(flat.block, flat.unitNo),
  ];
  if (names.isEmpty) return null;
  final missing = prorationEnabled ? 'malik' : 'malik veya sakin';
  return '${names.length} dairede kayıtlı $missing yok, bu dairelere '
      'tahakkuk yapılmaz: ${names.join(', ')}';
}

/// The 15th of the month, or the next 15th when that day has passed and the
/// period still accepts it. A long past month keeps its own 15th.
DateTime defaultAccrualDueDate(DateTime period, DateTime now) {
  final own = DateTime(period.year, period.month, 15);
  final today = DateTime(now.year, now.month, now.day);
  if (!own.isBefore(today)) return own;
  final next = DateTime(period.year, period.month + 1, 15);
  return next.isBefore(today) ? own : next;
}

bool isPastDueDate(DateTime dueDate, DateTime now) =>
    dueDate.isBefore(DateTime(now.year, now.month, now.day));

/// The first month a site that opened on [openingDate] can bill: the month must
/// start on or after that day (SPEC-010).
DateTime firstBillableMonth(DateTime openingDate) => DateTime(
  openingDate.year,
  openingDate.month + (openingDate.day == 1 ? 0 : 1),
);

/// Null when there are no confirmed opening balances, or they cannot be read
/// (the server still refuses an earlier month).
Future<DateTime?> _firstBillable(OpeningBalanceRepository? openings) async {
  try {
    final opening =
        await (openings ?? RepositoryRegistry.openingBalancesOrNull())?.load();
    final date = opening?.draft?.openingDate;
    if (opening == null || !opening.confirmed || date == null) return null;
    return firstBillableMonth(date);
  } catch (error) {
    AppLogger.warn('opening date unreadable', tag: 'Dues', error: error);
    return null;
  }
}

/// Selects the snackbar kind for a bulk accrual response.
///
/// A failed request uses [ToastKind.error], a duplicate period uses
/// [ToastKind.info], and an attempt that accrued zero flats (for instance when
/// every flat was skipped or had no owner) uses [ToastKind.warning] so it never
/// shows a green success check.
ToastKind accrualResultToastKind(Map<String, dynamic> result) {
  if (result['success'] == false) return ToastKind.error;
  if (result['already_accrued'] == true) return ToastKind.info;
  final rawCount = result['newly_accrued_units_count'];
  final newlyAccruedCount = rawCount is int
      ? rawCount
      : int.tryParse(rawCount?.toString() ?? '');
  if (newlyAccruedCount == 0) return ToastKind.warning;
  return ToastKind.success;
}

Future<void> showAccrueDuesDialog(
  BuildContext context,
  DashboardController controller, {
  OpeningBalanceRepository? openings,
}) async {
  // The dialog moves to the site date when it arrives.
  var today = cachedSiteToday() ?? DateTime.now();
  final siteToday = loadSiteToday();
  var awaitingSiteToday = true;
  var picked = false;
  String selectedMonth = controller.selectedDuesMonth;
  if (selectedMonth.isEmpty) selectedMonth = _formatTurkishMonth(today);
  final firstMonth = await _firstBillable(openings);
  if (!context.mounted) return;
  var initialPeriod = _parseTurkishMonth(selectedMonth);
  if (firstMonth != null && initialPeriod.isBefore(firstMonth)) {
    initialPeriod = firstMonth;
    selectedMonth = _formatTurkishMonth(firstMonth);
  }
  DateTime selectedDueDate = defaultAccrualDueDate(initialPeriod, today);
  final isDark = AppColors.isDark(context);
  // An unreadable policy falls back to the rule without proration.
  final proration = Future.sync(
    () => RepositoryRegistry.accrualSettings().prorationPolicy(
      siteId: controller.currentManagedSite?.id,
    ),
  ).catchError((Object _) => false);

  await showSpPage<Object?>(
    context: context,
    builder: (ctx) {
      bool isSubmitting = false;

      return StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          if (awaitingSiteToday) {
            awaitingSiteToday = false;
            siteToday.then((date) {
              if (date == null || !dialogCtx.mounted) return;
              setDialogState(() {
                today = date;
                if (picked) return;
                if (controller.selectedDuesMonth.isEmpty) {
                  selectedMonth = _formatTurkishMonth(
                    firstMonth != null && date.isBefore(firstMonth)
                        ? firstMonth
                        : date,
                  );
                }
                selectedDueDate = defaultAccrualDueDate(
                  _parseTurkishMonth(selectedMonth),
                  date,
                );
              });
            });
          }
          return SpAlertPage(
            backgroundColor: isDark ? AppColors.darkCard : AppColors.lightCard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.accentGreen.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.event_repeat,
                    color: AppColors.accentGreen,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Toplu Aidat Tahakkuku',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tüm bağımsız bölümler için aylık aidat borç tahakkukunu başlatın.',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 13,
                  ),
                ),
                if (firstMonth != null)
                  testId(
                    'accrual_dialog_first_month',
                    Text(
                      'Açılış tarihinden önceki aylar tahakkuk ettirilemez; '
                      'ilk ay ${_formatTurkishMonth(firstMonth)}.',
                      key: const Key('accrual_dialog_first_month'),
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkSurface
                        : AppColors.lightSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border(context)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              'Tahakkuk Dönemi:',
                              style: TextStyle(
                                color: AppColors.textSecondary(context),
                                fontSize: 13,
                              ),
                            ),
                          ),
                          testId(
                            'accrual_dialog_period',
                            TextButton.icon(
                              onPressed: isSubmitting
                                  ? null
                                  : () async {
                                      final options =
                                          List<DateTime>.generate(
                                                13,
                                                (index) => DateTime(
                                                  today.year,
                                                  today.month - 6 + index,
                                                ),
                                              )
                                              .where(
                                                (month) =>
                                                    !(firstMonth != null &&
                                                        month.isBefore(
                                                          firstMonth,
                                                        )),
                                              )
                                              .toList();
                                      final choice =
                                          await showSpSelection<DateTime>(
                                            context: dialogCtx,
                                            title: 'Tahakkuk Dönemi Seçin',
                                            options: options,
                                            selected: _parseTurkishMonth(
                                              selectedMonth,
                                            ),
                                            labelOf: _formatTurkishMonth,
                                            idOf: (month) =>
                                                'accrual_month_${month.year}_${month.month}',
                                          );
                                      if (choice != null) {
                                        setDialogState(() {
                                          picked = true;
                                          selectedMonth = _formatTurkishMonth(
                                            choice,
                                          );
                                          selectedDueDate =
                                              defaultAccrualDueDate(
                                                choice,
                                                today,
                                              );
                                        });
                                      }
                                    },
                              icon: const Icon(
                                Icons.calendar_month_outlined,
                                size: 18,
                              ),
                              label: Text(
                                selectedMonth,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      FutureBuilder<bool>(
                        future: proration,
                        builder: (context, snapshot) {
                          return testId(
                            'accrual_dialog_tariffs',
                            Text(
                              accrualTariffSummary(
                                controller.homeOwners,
                                controller.houseTypes,
                                findDuesPeriod(
                                  controller.duesPeriods,
                                  selectedMonth,
                                ),
                                prorationEnabled: snapshot.data ?? false,
                                monthFlats: controller.flatsOfMonth(
                                  selectedMonth,
                                ),
                              ),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary(context),
                                fontSize: 13,
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              'Son Ödeme Tarihi:',
                              style: TextStyle(
                                color: AppColors.textSecondary(context),
                                fontSize: 13,
                              ),
                            ),
                          ),
                          testId(
                            'accrual_dialog_due_date',
                            TextButton.icon(
                              onPressed: isSubmitting
                                  ? null
                                  : () async {
                                      final choice = await showDatePicker(
                                        context: dialogCtx,
                                        initialDate: selectedDueDate,
                                        firstDate: DateTime(2000),
                                        lastDate: DateTime(2100),
                                        helpText: 'Son ödeme tarihini seçin',
                                      );
                                      if (choice != null)
                                        setDialogState(() {
                                          picked = true;
                                          selectedDueDate = choice;
                                        });
                                    },
                              icon: const Icon(Icons.event_outlined, size: 18),
                              label: Text(
                                '${selectedDueDate.day.toString().padLeft(2, '0')}.${selectedDueDate.month.toString().padLeft(2, '0')}.${selectedDueDate.year}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (isPastDueDate(selectedDueDate, today)) ...[
                  const SizedBox(height: 12),
                  testId(
                    'accrual_dialog_past_due',
                    Text(
                      HandoffStrings.accrualPastDueDate,
                      style: TextStyle(
                        color: AppColors.warningText(context),
                        fontSize: 13,
                      ),
                    ),
                    label: HandoffStrings.accrualPastDueDate,
                  ),
                ],
                FutureBuilder<bool>(
                  future: proration,
                  builder: (context, snapshot) {
                    final warning = accrualOwnerlessWarning(
                      controller.monthFlats,
                      prorationEnabled: snapshot.data ?? false,
                    );
                    if (warning == null) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 12),
                        testId(
                          'accrual_dialog_ownerless',
                          Text(
                            warning,
                            style: TextStyle(
                              color: AppColors.textPrimary(context),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.accentCyan.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.accentCyan.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        SpIcons.info,
                        color: AppColors.accentCyan,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Avans bakiyesi bulunan daireler tahakkuk anında otomatik olarak mahsup edilecektir. Mükerrer tahakkuklar sistem tarafından engellenir.',
                          style: TextStyle(
                            color: AppColors.textPrimary(context),
                            fontSize: 12,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              testId(
                'btn_cancel_period_accrual',
                TextButton(
                  key: const Key('btn_cancel_period_accrual'),
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.pop(dialogCtx),
                  child: const Text(AppStrings.cancel),
                ),
              ),
              testId(
                'btn_confirm_period_accrual',
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.successFill,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed:
                      isSubmitting ||
                          !canAccrueDuesPeriod(
                            controller.duesPeriods,
                            selectedMonth,
                          )
                      ? null
                      : () async {
                          setDialogState(() => isSubmitting = true);
                          final result = await controller.accrueMonthlyDues(
                            period: selectedMonth,
                            dueDate: selectedDueDate,
                          );
                          await controller.fetchDuesPeriods();
                          if (context.mounted) {
                            Navigator.pop(dialogCtx);
                            final msg = result['message'] as String? ?? '';
                            ScaffoldMessenger.of(context)
                              ..removeCurrentSnackBar()
                              ..showSnackBar(
                                spSnackBar(
                                  kind: accrualResultToastKind(result),
                                  content: testId(
                                    'snackbar_accrual_result',
                                    Text(msg),
                                  ),
                                ),
                              );
                          }
                        },
                  child: isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : !canAccrueDuesPeriod(
                          controller.duesPeriods,
                          selectedMonth,
                        )
                      ? Text(
                          duesPeriodAccrualActionLabel(
                            controller.duesPeriods,
                            selectedMonth,
                          ),
                        )
                      : const Text('Tahakkuk Ettir'),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}
