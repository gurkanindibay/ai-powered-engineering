part of 'owners_residents_module_page.dart';

extension _OccupancySettlementGuard on _OwnersResidentsModulePageState {
  /// Refund or transfer of the departing tenant's credit, from their own
  /// statement section, never the flat's total.
  Widget _tenantAdvanceFields(
    Future<ResidentStatement> statement, {
    required AdvanceExitSettlementChoice choice,
    required ValueChanged<AdvanceExitSettlementChoice> onChoiceChanged,
    required TextEditingController amountController,
    required ValueChanged<Decimal?> onAmountChanged,
  }) => FutureBuilder<ResidentStatement>(
    future: statement,
    builder: (context, snapshot) => AdvanceExitSettlementFields(
      advanceBalance:
          snapshot.data?.debtors
              .where((d) => d.debtorType == 'TENANT' && !d.isFormer)
              .firstOrNull
              ?.advanceBalance ??
          Decimal.zero,
      choice: choice,
      onChoiceChanged: onChoiceChanged,
      sourceDebtor: 'TENANT',
      amountController: amountController,
      onAmountChanged: onAmountChanged,
    ),
  );

  Future<Decimal?> _tenantAdvanceOf(Future<ResidentStatement> future) async {
    try {
      final statement = await future;
      return statement.debtors
              .where((d) => d.debtorType == 'TENANT' && !d.isFormer)
              .firstOrNull
              ?.advanceBalance ??
          Decimal.zero;
    } catch (_) {
      // The server remains the final guard when the statement cannot be read.
      return null;
    }
  }

  Future<bool> _blockTenantAdvanceOverBalance(
    BuildContext context, {
    required AdvanceExitSettlementChoice choice,
    required Decimal? amount,
    required Future<ResidentStatement>? statement,
  }) async {
    if (choice == AdvanceExitSettlementChoice.keep || statement == null) {
      return false;
    }
    final balance = await _tenantAdvanceOf(statement);
    // A missing balance skips only this client check; the server still refuses
    // an over-advance settlement.
    if (balance == null || amount == null || amount <= balance) return false;
    if (context.mounted) {
      SpToast.error(
        context,
        'Tutar avans bakiyesini aşamaz (${formatTry(balance)}).',
      );
    }
    return true;
  }
}
