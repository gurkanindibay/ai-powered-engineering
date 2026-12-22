import 'package:sitepulse_domain/domain/models/auth_models.dart';

/// Permissions of a session built without a server (test mode and previews).
///
/// Mirrors `Permission::permissions_for_role` in
/// `backend/src/models/permissions.rs`; `permissions_page_test.dart` compares them.
List<PermissionScope> permissionScopesFor(UserRole role) =>
    PermissionScope.granted(switch (role) {
      UserRole.saasAdmin => const [
        'TENANT_MANAGE',
        'ANNOUNCEMENT_BROADCAST',
        'ROLE_GRANT',
        'AUDIT_LOG_READ',
        'SUPPORT_ACCESS',
        'PLATFORM_INTEGRATION_CONFIGURE',
      ],
      UserRole.siteManager => const [
        'UNIT_READ',
        'PAYMENT_RECORD_MANUAL',
        'PAYMENT_REVERSE',
        'BANK_ACCOUNT_MANAGE',
        'RECONCILIATION_CONFIRM',
        'ROLE_GRANT',
        'AUDIT_LOG_READ',
        'AUDIT_LOG_EXPORT',
        'SITE_MANAGE',
        'RESIDENT_INVITE_SITE',
        'RESIDENT_APPROVE',
        'LEDGER_MANAGE_ALL',
        'ANNOUNCEMENT_BROADCAST',
        'FINANCE_READ',
        'FINANCE_EXPORT',
        'PERIOD_CLOSE',
        'ADJUSTMENT_POST',
        'FINANCE_MANAGE',
        'EXPENSE_APPROVE',
        'ADJUSTMENT_APPROVE',
        'GOVERNANCE_MANAGE',
        'PORTFOLIO_READ',
        'PERSON_READ',
        'PERSON_MANAGE',
        'PERSON_IDENTITY_MANAGE',
        'OCCUPANCY_MANAGE',
        'UNIT_PAYMENT_PROFILE_MANAGE',
        'PERSON_EXPORT',
      ],
      UserRole.homeOwner => const [
        'UNIT_READ',
        'UNIT_PAY',
        'UNIT_INVITE_CO_RESIDENT',
        'UNIT_MANAGE_HOUSEHOLD',
        'UNIT_PAYMENT_PROFILE_MANAGE',
      ],
      UserRole.homeResident => const ['UNIT_READ', 'UNIT_PAY'],
      UserRole.auditor => const [
        'FINANCE_READ',
        'PERIOD_REVIEW',
        'PERIOD_READ',
        'PERIOD_REOPEN_APPROVE',
        'YEAR_AUDIT_SIGN',
        'EXPENSE_APPROVE',
        'AUDIT_LOG_READ',
      ],
      UserRole.accountant => const [
        'FINANCE_READ',
        'FINANCE_EXPORT',
        'PERIOD_CLOSE',
        'ADJUSTMENT_POST',
        'RECONCILIATION_CONFIRM',
        'ADJUSTMENT_APPROVE',
        'PERSON_READ',
      ],
    });
