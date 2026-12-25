import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';

import '../../testing/test_id.dart';

/// What the departing tenant leaves behind, shown by move-out and by the
/// one-step tenant change: open debt, late fee and advance credit.
class TenantExitSummary extends StatelessWidget {
  final StatementDebtor tenant;

  const TenantExitSummary({super.key, required this.tenant});

  @override
  Widget build(BuildContext context) {
    final hasDebt = tenant.totalOutstanding > Decimal.zero;
    return testId(
      'checkout_open_debt',
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Açık kiracı borcu · ${tenant.name} (sayfa açıldığındaki tutar)',
              ),
              const SizedBox(height: 8),
              testId(
                'checkout_debt_principal',
                Text('Anapara: ${formatTry(tenant.principalOutstanding)}'),
              ),
              testId(
                'checkout_debt_late_fee',
                Text(
                  'Gecikme tazminatı: ${formatTry(tenant.penaltyOutstanding)}',
                ),
              ),
              const Divider(),
              testId(
                'checkout_debt_total',
                Text(
                  'Toplam açık borç: ${formatTry(tenant.totalOutstanding)}',
                ),
              ),
              testId(
                'checkout_advance_credit',
                Text('Avans alacağı: ${formatTry(tenant.advanceBalance)}'),
              ),
              if (hasDebt) ...[
                const SizedBox(height: 8),
                testId(
                  'checkout_debt_next_step',
                  const Text(
                    'Borç ayrılan kiracının üzerinde kalır; Tahsilat ekranından tahsil edebilirsiniz. '
                    'Borç kapanmadan avans iade veya aktarım talebi açılamaz.',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Loads [statement] and shows the active tenant's [TenantExitSummary].
class TenantExitSection extends StatelessWidget {
  final Future<ResidentStatement> statement;
  final Widget Function(StatementDebtor tenant)? footer;

  const TenantExitSection({super.key, required this.statement, this.footer});

  @override
  Widget build(BuildContext context) => FutureBuilder<ResidentStatement>(
    future: statement,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: LinearProgressIndicator(),
        );
      }
      if (snapshot.hasError || snapshot.data == null) {
        return testId(
          'checkout_debt_error',
          const Text('Kiracı borç özeti yüklenemedi.'),
        );
      }
      final tenant = snapshot.data!.debtors
          .where((d) => d.debtorType == 'TENANT' && !d.isFormer)
          .firstOrNull;
      if (tenant == null) {
        return testId(
          'checkout_debt_error',
          const Text('Aktif kiracının borç özeti bulunamadı.'),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TenantExitSummary(tenant: tenant),
          if (footer != null) footer!(tenant),
        ],
      );
    },
  );
}
