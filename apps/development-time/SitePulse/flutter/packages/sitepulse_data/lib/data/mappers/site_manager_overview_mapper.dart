import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// Parsed site-manager overview data, kept independent of dashboard state.
class SiteManagerOverviewSnapshot {
  const SiteManagerOverviewSnapshot({
    required this.siteId,
    required this.siteName,
    required this.managerName,
    required this.managerEmail,
    required this.managedSite,
    required this.availablePeriods,
    required this.selectedPeriod,
    this.managedSites,
    this.flats,
    this.summary,
  });

  final String siteId;
  final String siteName;
  final String managerName;
  final String managerEmail;
  final TenantSiteItem managedSite;
  final List<TenantSiteItem>? managedSites;
  final List<String> availablePeriods;
  final String selectedPeriod;
  final List<FlatPaymentStatus>? flats;
  final ComplexCollectionSummary? summary;
}

/// Converts the site-admin overview payload into typed data without UI state.
SiteManagerOverviewSnapshot parseSiteManagerOverview(
  Map<String, dynamic> data, {
  TenantSiteItem? currentSite,
  required int currentFlatCount,
}) {
  final siteId = data['site_id'] as String? ?? currentSite?.id ?? '';
  final siteName = data['site_name'] as String? ?? currentSite?.name ?? '';
  final address = data['address'] as String? ?? '';
  final managerName = data['manager_name'] as String? ?? '';
  final managerEmail = data['manager_email'] as String? ?? '';
  final city = data['city'] as String? ?? currentSite?.city ?? '';
  final summaryJson = data['summary'] as Map<String, dynamic>?;
  final totalUnitsCount =
      (summaryJson?['total_units_count'] as num?)?.toInt() ?? currentFlatCount;

  final sitesJson = data['available_sites'] as List<dynamic>?;
  final managedSites = sitesJson == null || sitesJson.isEmpty
      ? null
      : sitesJson.map((value) {
          final item = value as Map<String, dynamic>;
          return TenantSiteItem(
            id: item['id'] as String? ?? '',
            name: item['name'] as String? ?? '',
            city: item['city'] as String? ?? '',
            address: item['address'] as String? ?? '',
            status: 'ACTIVE',
            planType: 'STANDARD',
            totalUnits: (item['total_units'] as num?)?.toInt() ?? 0,
            monthlyCollectionVolume: Decimal.zero,
            adminName: '',
            adminEmail: '',
            adminPhone: '',
            actionCount: 0,
          );
        }).toList();

  final periodsJson = data['available_periods'] as List<dynamic>?;
  final availablePeriods = <String>[];
  for (final value in periodsJson ?? const <dynamic>[]) {
    final period = value.toString();
    if (period.isNotEmpty && !availablePeriods.contains(period)) {
      availablePeriods.add(period);
    }
  }
  final selectedPeriod = data['selected_period'] as String?;
  final effectivePeriod = selectedPeriod != null && selectedPeriod.isNotEmpty
      ? selectedPeriod
      : availablePeriods.isNotEmpty
      ? availablePeriods.first
      : '';

  Decimal totalAdvanceFromFlats = Decimal.zero;
  final flatsJson = data['flats'] as List<dynamic>?;
  final seenKeys = <String>{};
  final parsedFlats = flatsJson == null ? null : <FlatPaymentStatus>[];
  for (final value in flatsJson ?? const <dynamic>[]) {
    final item = value as Map<String, dynamic>;
    final block = item['block'] as String? ?? '';
    final normalizedBlock = block
        .toUpperCase()
        .replaceAll('BLOK', '')
        .replaceAll(RegExp(r'[^A-Z0-9]'), '')
        .trim();
    final unitNo = (item['unit_no'] as num?)?.toInt() ?? 0;
    final key = '$normalizedBlock-$unitNo';
    if (normalizedBlock.isNotEmpty && unitNo > 0 && !seenKeys.add(key)) {
      continue;
    }
    final advance = readDecimal(item, 'advance_balance');
    totalAdvanceFromFlats += advance;
    parsedFlats!.add(
      FlatPaymentStatus(
        id: item['id'] as String? ?? '',
        block: block,
        unitNo: unitNo,
        residentName: item['resident_name'] as String? ?? '',
        hasOwner: item['has_owner'] as bool? ?? false,
        ownerName: item['owner_name'] as String? ?? '',
        amountDue: readDecimal(item, 'amount_due'),
        billedAmount: readDecimal(item, 'billed_amount'),
        collectedAmount: readDecimal(item, 'collected_amount'),
        advanceBalance: advance,
        olderDebt: readDecimal(item, 'older_debt'),
        daysOverdue: (item['days_overdue'] as num?)?.toInt() ?? 0,
        isPaid: item['is_paid'] as bool? ?? false,
        paidDateStr: item['paid_date_str'] as String?,
        houseType: item['house_type'] as String?,
        virtualIban: item['virtual_iban'] as String?,
        collectableDueIds: {
          for (final entry
              in (item['collectable_due_ids'] as Map<String, dynamic>? ?? {})
                  .entries)
            entry.key: (entry.value as List<dynamic>)
                .whereType<String>()
                .toList(),
        },
        openDebtors: [
          for (final debtor in (item['open_debtors'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>())
            OpenFlatDebtor(
              debtorType: debtor['debtor_type'] as String,
              personId: (debtor['person_id'] as num?)?.toInt(),
              name: debtor['name'] as String,
              amount: readDecimal(debtor, 'amount'),
              overdueAmount: readDecimal(debtor, 'overdue_amount'),
              dueIds: (debtor['due_ids'] as List<dynamic>? ?? const []).whereType<String>().toList(),
            ),
        ],
        openDebtsByRole: {
          for (final role
              in (item['open_debts_by_role'] as Map<String, dynamic>? ?? {})
                  .keys)
            role: readDecimal(
              item['open_debts_by_role'] as Map<String, dynamic>,
              role,
            ),
        },
        openDebtorNames:
            (item['open_debtor_names'] as List<dynamic>?)
                ?.whereType<String>()
                .toList() ??
            const [],
        overdueDebtorTypes:
            (item['overdue_debtor_types'] as List<dynamic>?)
                ?.whereType<String>()
                .toList() ??
            const [],
        registeredPayerNames:
            (item['registered_payer_names'] as List<dynamic>?)
                ?.map((name) => name.toString())
                .toList() ??
            const [],
      ),
    );
  }

  ComplexCollectionSummary? summary;
  if (summaryJson != null) {
    final backendAdvance = readDecimal(summaryJson, 'total_advance_balance');
    summary = ComplexCollectionSummary(
      totalExpected: readDecimal(summaryJson, 'total_expected'),
      totalCollected: readDecimal(summaryJson, 'total_collected'),
      totalOverdueWithInterest: readDecimal(
        summaryJson,
        'total_overdue_with_interest',
      ),
      totalAdvanceBalance: backendAdvance > Decimal.zero
          ? backendAdvance
          : totalAdvanceFromFlats,
      paidUnitsCount: (summaryJson['paid_units_count'] as num?)?.toInt() ?? 0,
      overdueUnitsCount:
          (summaryJson['overdue_units_count'] as num?)?.toInt() ?? 0,
      totalUnitsCount: totalUnitsCount,
    );
  }

  return SiteManagerOverviewSnapshot(
    siteId: siteId,
    siteName: siteName,
    managerName: managerName,
    managerEmail: managerEmail,
    managedSite: TenantSiteItem(
      id: siteId,
      name: siteName,
      city: city,
      address: address,
      status: 'ACTIVE',
      planType: 'STANDARD',
      totalUnits: totalUnitsCount,
      monthlyCollectionVolume: readDecimal(summaryJson, 'total_expected'),
      adminName: managerName,
      adminEmail: managerEmail,
      adminPhone: '',
      actionCount: 0,
    ),
    managedSites: managedSites,
    availablePeriods: availablePeriods,
    selectedPeriod: effectivePeriod,
    flats: parsedFlats,
    summary: summary,
  );
}
