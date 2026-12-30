import 'package:sitepulse/l10n/handoff_strings.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/text/block_code.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';

/// Marks an application the server will always refuse to approve.
const ownerExistsWarningCode = 'owner_exists';

/// Describes a warning on a pending registration queue card.
class RegistrationQueueWarning {
  final String code;
  final String message;
  final SpTone tone;
  final IconData icon;

  const RegistrationQueueWarning({
    required this.code,
    required this.message,
    required this.tone,
    required this.icon,
  });
}

/// Computes actionable warnings for a pending registration card without mutating state.
///
/// Missing-unit and occupied-unit warnings require [flats] (the site's `flatsList`)
/// to be loaded; when [flats] is empty, only duplicate pending requests are checked.
List<RegistrationQueueWarning> registrationQueueWarnings({
  required RegistrationRequestItem request,
  required List<RegistrationRequestItem> allPending,
  required List<FlatPaymentStatus> flats,
}) {
  final warnings = <RegistrationQueueWarning>[];
  // NOTE(#1493): ASCII-equivalent trim/lowercase matches standard addresses;
  // mirror the backend's NormalizedEmail rule if non-ASCII local parts are added.
  final reqEmail = request.email.trim().toLowerCase();

  final isDuplicate = allPending.any(
    (other) =>
        other.id != request.id &&
        other.unitNo == request.unitNo &&
        isSameBlockLabel(other.block, request.block) &&
        other.email.trim().toLowerCase() == reqEmail,
  );
  if (isDuplicate) {
    warnings.add(
      const RegistrationQueueWarning(
        code: 'duplicate',
        message: AppStrings.registrationWarningDuplicate,
        tone: SpTone.warning,
        icon: Icons.copy_all_outlined,
      ),
    );
  }

  if (flats.isNotEmpty) {
    FlatPaymentStatus? matchedFlat;
    for (final flat in flats) {
      if (flat.unitNo == request.unitNo &&
          isSameBlockLabel(flat.block, request.block)) {
        matchedFlat = flat;
        break;
      }
    }

    if (matchedFlat == null) {
      warnings.add(
        const RegistrationQueueWarning(
          code: 'missing_unit',
          message: AppStrings.registrationWarningMissingUnit,
          tone: SpTone.danger,
          icon: Icons.error_outline,
        ),
      );
    } else if (!request.isResident && matchedFlat.hasOwner) {
      warnings.add(
        RegistrationQueueWarning(
          code: ownerExistsWarningCode,
          message: AppStrings.registrationWarningOwnerExists(
            matchedFlat.ownerName,
          ),
          tone: SpTone.danger,
          icon: Icons.error_outline,
        ),
      );
    } else if (matchedFlat.hasOwner &&
        (!matchedFlat.hasResident ||
            matchedFlat.residentName == matchedFlat.ownerName)) {
      // The flat list names the owner even when they do not live there, so
      // only the ownership can be stated.
      warnings.add(
        RegistrationQueueWarning(
          code: 'occupied_unit',
          message: HandoffStrings.registrationWarningRegisteredOwner(
            matchedFlat.ownerName,
          ),
          tone: SpTone.warning,
          icon: Icons.person_outline,
        ),
      );
    } else if (matchedFlat.hasResident &&
        request.isResident &&
        foldTurkish(matchedFlat.residentName.trim()) ==
            foldTurkish(request.fullName.trim())) {
      warnings.add(
        RegistrationQueueWarning(
          code: 'existing_resident',
          message: AppStrings.registrationWarningExistingResident(
            matchedFlat.residentName,
          ),
          tone: SpTone.neutral,
          icon: Icons.person_outline,
        ),
      );
    } else if (matchedFlat.hasResident) {
      warnings.add(
        RegistrationQueueWarning(
          code: 'occupied_unit',
          message: AppStrings.registrationWarningOccupiedUnit(
            matchedFlat.residentName,
          ),
          tone: SpTone.warning,
          icon: Icons.person_outline,
        ),
      );
    }
  }

  return warnings;
}

/// Renders compact inline warnings on a pending registration card.
class PendingRegistrationWarnings extends StatelessWidget {
  final String requestId;
  final List<RegistrationQueueWarning> warnings;

  const PendingRegistrationWarnings({
    super.key,
    required this.requestId,
    required this.warnings,
  });

  @override
  Widget build(BuildContext context) {
    if (warnings.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.sm),
        for (final warning in warnings) ...[
          testId(
            'pending_warning_${requestId}_${warning.code}',
            Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.xs),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: warning.tone.tint(context),
                borderRadius: BorderRadius.circular(AppRadius.chip),
                border: Border.all(
                  color: warning.tone.accent(context).withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    warning.icon,
                    size: 16,
                    color: warning.tone.foreground(context),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      warning.message,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: warning.tone.foreground(context),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
