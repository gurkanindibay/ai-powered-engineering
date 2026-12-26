part of 'manager_cockpit_view.dart';

extension _PendingRequestCard on ManagerCockpitView {
  Widget _buildPendingRequestCard(BuildContext context, RegistrationRequestItem req) {
    final warnings = registrationQueueWarnings(
      request: req,
      allPending: controller.pendingRegistrations,
      flats: controller.flatsList,
    );
    return testId('pending_card_${req.id}', Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: Text(
                '${unitLabel(req.block, req.unitNo)} • ${req.isResident ? 'Ev Sakini' : 'Kat Maliki'}',
                style: TextStyle(
                  color: AppColors.primaryText(context),
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              )),
              Flexible(child: Text(
                submissionAge(req.timeAgoStr),
                style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
              )),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            req.fullName,
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${req.phone} • ${req.email}',
            style: TextStyle(color: AppColors.textSecondary(context), fontSize: 12),
          ),
          PendingRegistrationWarnings(
            requestId: req.id,
            warnings: warnings,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              // Only actions that can succeed are offered.
              if (!warnings.any((w) => w.code == ownerExistsWarningCode)) ...[
                Expanded(
                  child: ApproveRegistrationButton(
                    key: ValueKey(req.id),
                    request: req,
                    homeOwners: () => controller.homeOwners,
                    loadHomeOwners: controller.fetchHomeOwners,
                    occupancyState: controller.fetchOccupancyState,
                    approve: (date) =>
                        controller.approveRegistration(req.id, moveInDate: date),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              testId('btn_reject_${req.id}', OutlinedButton(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final reason = await showSpPage<String>(
                    context: context,
                    builder: (_) => RegistrationRejectReasonPage(
                      requestId: req.id,
                      applicantName: req.fullName,
                    ),
                  );
                  if (reason == null) return;
                  final result = await controller.rejectRegistration(
                    req.id,
                    reason: reason.isEmpty ? null : reason,
                  );
                  final error = result.error;
                  if (error != null) {
                    SpToast.showOn(messenger, error, ToastKind.error);
                  } else if (result.rejected) {
                    SpToast.showOn(
                      messenger,
                      AppStrings.registrationRejected,
                      ToastKind.success,
                    );
                  }
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.accentRed,
                  side: const BorderSide(color: AppColors.accentRed),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('Reddet', style: TextStyle(fontSize: 12)),
              )),
            ],
          ),
        ],
      ),
    ));
  }
}
