import 'package:sitepulse_data/data/datasources/finance_operations_remote_datasource.dart';
import 'package:flutter/foundation.dart';

import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_accountant_repository.dart';
import 'package:sitepulse_data/data/repositories/api_accrual_correction_repository.dart';
import 'package:sitepulse_data/data/repositories/api_accrual_settings_repository.dart';
import 'package:sitepulse_data/data/repositories/api_past_unit_repository.dart';
import 'package:sitepulse_data/data/repositories/api_professional_repository.dart';
import 'package:sitepulse_data/data/repositories/api_auth_security_repository.dart';
import 'package:sitepulse_data/data/repositories/api_capital_projects_repository.dart';
import 'package:sitepulse_data/data/repositories/api_management_term_repository.dart';
import 'package:sitepulse_data/data/repositories/api_opening_balance_repository.dart';
import 'package:sitepulse_data/data/repositories/api_fiscal_year_repository.dart';
import 'package:sitepulse_data/data/repositories/api_payments_phase2_repository.dart';
import 'package:sitepulse_data/data/repositories/api_payments_phase3_repository.dart';
import 'package:sitepulse_data/data/repositories/api_payments_repository.dart';
import 'package:sitepulse_data/data/repositories/api_person_repository.dart';
import 'package:sitepulse_data/data/repositories/api_public_registration_repository.dart';
import 'package:sitepulse_data/data/repositories/api_reconciliation_repository.dart';
import 'package:sitepulse_data/data/repositories/api_residents_repository.dart';
import 'package:sitepulse_data/data/repositories/api_statement_balance_repository.dart';

bool _dataRepositoriesRegistered = false;

/// Registers the default [lib/data/] repository implementations in
/// [RepositoryRegistry] for composition roots and legacy callers.
void registerDataRepositories({SitePulseApiClient? client}) {
  final resolvedClient = client ?? SitePulseApiClient.shared;
  final personRepo = ApiPersonRepository(client: resolvedClient);
  final phase2Repo = ApiPaymentsPhase2Repository(client: resolvedClient);
  final phase3Repo = ApiPaymentsPhase3Repository(client: resolvedClient);
  final paymentsRepo = ApiPaymentsRepository(
    client: resolvedClient,
    paymentsPhase3Repository: phase3Repo,
  );
  final authSecurityRepo = ApiAuthSecurityRepository(client: resolvedClient);
  final capitalProjectsRepo = ApiCapitalProjectsRepository(
    client: resolvedClient,
  );
  final statementBalanceRepo = ApiStatementBalanceRepository(
    client: resolvedClient,
  );
  final reconciliationRepo = ApiReconciliationRepository(
    client: resolvedClient,
  );
  final residentsRepo = ApiResidentsRepository(
    client: resolvedClient,
    personDirectory: personRepo,
  );

  final fiscalYearRepo = ApiFiscalYearRepository(client: resolvedClient);
  final managementTermRepo = ApiManagementTermRepository(
    client: resolvedClient,
  );
  final openingBalanceRepo = ApiOpeningBalanceRepository(
    client: resolvedClient,
  );
  final accountantRepo = ApiAccountantRepository(client: resolvedClient);
  final pastUnitRepo = ApiPastUnitRepository(client: resolvedClient);
  final professionalRepo = ApiProfessionalRepository(client: resolvedClient);
  final publicRegistrationRepo = ApiPublicRegistrationRepository(
    client: resolvedClient,
  );
  final accrualSettingsRepo = ApiAccrualSettingsRepository(
    client: resolvedClient,
  );
  final accrualCorrectionRepo = ApiAccrualCorrectionRepository(
    client: resolvedClient,
  );
  RepositoryRegistry.register(
    person: () => personRepo,
    personDirectory: () => personRepo,
    paymentsPhase2: () => phase2Repo,
    paymentsPhase3: () => phase3Repo,
    financeOperations: () => FinanceOperationsRemoteDatasource(resolvedClient),
    payments: () => paymentsRepo,
    authSecurity: () => authSecurityRepo,
    capitalProjects: () => capitalProjectsRepo,
    reconciliation: () => reconciliationRepo,
    residents: () => residentsRepo,
    fiscalYears: () => fiscalYearRepo,
    statementBalances: () => statementBalanceRepo,
    openingBalances: () => openingBalanceRepo,
    managementTerms: () => managementTermRepo,
    accountant: () => accountantRepo,
    pastUnits: () => pastUnitRepo,
    professionals: () => professionalRepo,
    publicRegistration: () => publicRegistrationRepo,
    accrualSettings: () => accrualSettingsRepo,
    accrualCorrections: () => accrualCorrectionRepo,
  );
  _dataRepositoriesRegistered = true;
}

/// Ensures [registerDataRepositories] has run at least once with default bindings.
void ensureDataRepositoriesRegistered() {
  if (!_dataRepositoriesRegistered) {
    registerDataRepositories();
  }
}

/// Resets registration state and cached bindings in tests.
@visibleForTesting
void resetDataRepositoriesForTest() {
  _dataRepositoriesRegistered = false;
  // ignore: invalid_use_of_visible_for_testing_member
  RepositoryRegistry.resetForTest();
}
