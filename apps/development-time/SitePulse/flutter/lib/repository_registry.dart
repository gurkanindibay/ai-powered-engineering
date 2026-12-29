import 'package:meta/meta.dart';

import 'package:sitepulse_domain/domain/repositories/opening_balance_repository.dart';
import 'package:sitepulse_domain/domain/repositories/past_unit_repository.dart';
import 'package:sitepulse_domain/domain/repositories/accountant_repository.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_settings_repository.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse_domain/domain/repositories/capital_projects_repository.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';
import 'package:sitepulse_domain/domain/repositories/management_term_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import 'package:sitepulse_domain/domain/repositories/professional_repository.dart';
import 'package:sitepulse_domain/domain/repositories/public_registration_repository.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';
import 'package:sitepulse_domain/domain/repositories/statement_balance_repository.dart';

/// Composition hooks connecting abstract domain repository interfaces to concrete
/// `lib/data/` implementations at application startup without adding `data/`
/// imports inside `lib/domain/` or `lib/ui/`.
class RepositoryRegistry {
  RepositoryRegistry._();

  static PersonRepository Function()? _person;
  static PersonDirectoryGateway Function()? _personDirectory;
  static PaymentsPhase2Repository Function()? _paymentsPhase2;
  static PaymentsPhase3Repository Function()? _paymentsPhase3;
  static FinanceOperationsRepository Function()? _financeOperations;
  static PaymentsRepository Function()? _payments;
  static AuthSecurityRepository Function()? _authSecurity;
  static CapitalProjectsRepository Function()? _capitalProjects;
  static ReconciliationRepository Function()? _reconciliation;
  static ResidentsRepository Function()? _residents;
  static FiscalYearRepository Function()? _fiscalYears;
  static StatementBalanceRepository Function()? _statementBalances;
  static ManagementTermRepository Function()? _managementTerms;
  static OpeningBalanceRepository Function()? _openingBalances;
  static AccountantRepository Function()? _accountant;
  static PastUnitRepository Function()? _pastUnits;
  static ProfessionalRepository Function()? _professionals;
  static PublicRegistrationRepository Function()? _publicRegistration;
  static AccrualSettingsRepository Function()? _accrualSettings;
  static AccrualCorrectionRepository Function()? _accrualCorrections;
  static Future<void> Function()? _sessionRefresh;
  static String Function()? _currentUserId;

  static void register({
    required PersonRepository Function() person,
    required PersonDirectoryGateway Function() personDirectory,
    required PaymentsPhase2Repository Function() paymentsPhase2,
    required PaymentsPhase3Repository Function() paymentsPhase3,
    FinanceOperationsRepository Function()? financeOperations,
    required PaymentsRepository Function() payments,
    required AuthSecurityRepository Function() authSecurity,
    required CapitalProjectsRepository Function() capitalProjects,
    ReconciliationRepository Function()? reconciliation,
    ResidentsRepository Function()? residents,
    FiscalYearRepository Function()? fiscalYears,
    StatementBalanceRepository Function()? statementBalances,
    ManagementTermRepository Function()? managementTerms,
    OpeningBalanceRepository Function()? openingBalances,
    AccountantRepository Function()? accountant,
    PastUnitRepository Function()? pastUnits,
    ProfessionalRepository Function()? professionals,
    PublicRegistrationRepository Function()? publicRegistration,
    AccrualSettingsRepository Function()? accrualSettings,
    AccrualCorrectionRepository Function()? accrualCorrections,
  }) {
    _person = person;
    _personDirectory = personDirectory;
    _paymentsPhase2 = paymentsPhase2;
    _paymentsPhase3 = paymentsPhase3;
    _financeOperations = financeOperations;
    _payments = payments;
    _authSecurity = authSecurity;
    _capitalProjects = capitalProjects;
    _reconciliation = reconciliation;
    _residents = residents;
    _fiscalYears = fiscalYears;
    _statementBalances = statementBalances;
    _managementTerms = managementTerms;
    _openingBalances = openingBalances;
    _accountant = accountant;
    _pastUnits = pastUnits;
    _professionals = professionals;
    _publicRegistration = publicRegistration;
    _accrualSettings = accrualSettings;
    _accrualCorrections = accrualCorrections;
  }

  @visibleForTesting
  static void resetForTest() {
    _person = null;
    _personDirectory = null;
    _paymentsPhase2 = null;
    _paymentsPhase3 = null;
    _financeOperations = null;
    _payments = null;
    _authSecurity = null;
    _capitalProjects = null;
    _reconciliation = null;
    _residents = null;
    _fiscalYears = null;
    _statementBalances = null;
    _managementTerms = null;
    _openingBalances = null;
    _accountant = null;
    _pastUnits = null;
    _professionals = null;
    _publicRegistration = null;
    _accrualSettings = null;
    _accrualCorrections = null;
    _sessionRefresh = null;
    _currentUserId = null;
  }

  static void registerSessionRefresh(Future<void> Function()? refresh) {
    _sessionRefresh = refresh;
  }

  static Future<void> Function()? sessionRefreshOrNull() => _sessionRefresh;

  static void registerCurrentUserId(String Function()? userId) {
    _currentUserId = userId;
  }

  /// The signed-in user's id, or null when no session is registered.
  static String? currentUserIdOrNull() => _currentUserId?.call();

  static PersonRepository person() => _require(_person, 'PersonRepository')();

  static PersonDirectoryGateway personDirectory() =>
      _require(_personDirectory, 'PersonDirectoryGateway')();

  static PaymentsPhase2Repository paymentsPhase2() =>
      _require(_paymentsPhase2, 'PaymentsPhase2Repository')();

  /// Null when none is registered, so optional receipt lookups can fall back cleanly.
  static PaymentsPhase2Repository? paymentsPhase2OrNull() =>
      _paymentsPhase2?.call();

  static FinanceOperationsRepository financeOperations() =>
      _require(_financeOperations, 'FinanceOperationsRepository')();

  static PaymentsPhase3Repository paymentsPhase3() =>
      _require(_paymentsPhase3, 'PaymentsPhase3Repository')();

  static PaymentsRepository payments() =>
      _require(_payments, 'PaymentsRepository')();

  static AuthSecurityRepository authSecurity() =>
      _require(_authSecurity, 'AuthSecurityRepository')();

  static CapitalProjectsRepository capitalProjects() =>
      _require(_capitalProjects, 'CapitalProjectsRepository')();

  static ReconciliationRepository reconciliation() =>
      _require(_reconciliation, 'ReconciliationRepository')();

  static ResidentsRepository residents() =>
      _require(_residents, 'ResidentsRepository')();

  static AccountantRepository accountant() =>
      _require(_accountant, 'AccountantRepository')();

  static ProfessionalRepository professionals() =>
      _require(_professionals, 'ProfessionalRepository')();

  static PublicRegistrationRepository publicRegistration() =>
      _require(_publicRegistration, 'PublicRegistrationRepository')();

  static FiscalYearRepository fiscalYears() =>
      _require(_fiscalYears, 'FiscalYearRepository')();

  static AccrualSettingsRepository accrualSettings() =>
      _require(_accrualSettings, 'AccrualSettingsRepository')();

  static AccrualCorrectionRepository accrualCorrections() =>
      _require(_accrualCorrections, 'AccrualCorrectionRepository')();

  /// Null when none is registered, so the surrounding screen hides the card.
  static StatementBalanceRepository? statementBalancesOrNull() =>
      _statementBalances?.call();

  /// Changes when another management-terms repository is registered.
  static Object? get managementTermsSource => _managementTerms;

  /// Null when none is registered, so the surrounding screen hides the card.
  static ManagementTermRepository? managementTermsOrNull() =>
      _managementTerms?.call();

  /// Null when none is registered, so the surrounding screen hides the entry.
  static OpeningBalanceRepository? openingBalancesOrNull() =>
      _openingBalances?.call();

  /// Null when none is registered, so the surrounding screen hides the card.
  static PastUnitRepository? pastUnitsOrNull() => _pastUnits?.call();

  static T _require<T>(T? value, String name) {
    if (value == null) {
      throw StateError(
        '$name has not been registered. Call registerDataRepositories() or inject a repository explicitly.',
      );
    }
    return value;
  }
}
