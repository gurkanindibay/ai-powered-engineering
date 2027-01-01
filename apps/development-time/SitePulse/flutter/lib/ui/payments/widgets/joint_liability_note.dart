import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/joint_liability_strings.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

/// Whether the tenant section carries a debt the owner is jointly liable for.
bool hasTenantJointLiability(StatementDebtor debtor) =>
    debtor.debtorType == 'TENANT' &&
    debtor.openItems.any((item) => item.isJointlyLiable);

/// One plain line explaining joint liability under tenant debts (UX11-10).
Widget jointLiabilityNote(BuildContext context, {required bool owner}) =>
    Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        owner
            ? JointLiabilityStrings.ownerExplanation
            : JointLiabilityStrings.tenantExplanation,
        style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
      ),
    );
