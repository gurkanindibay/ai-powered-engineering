import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../../testing/test_id.dart';
import '../../dashboard/dashboard_controller.dart';
import '../../design_system/sp_feedback.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../sp_dialog_pages.dart';
import 'dues_accrual_dialog.dart';

/// Billing periods of the site with their state and open / close actions.
class DuesPeriodMatrix extends StatelessWidget {
  final DashboardController controller;

  const DuesPeriodMatrix({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    String stateLabel(DuesPeriodStatus status) => switch (status) {
      DuesPeriodStatus.draft => 'TASLAK',
      DuesPeriodStatus.active => 'AÇIK',
      DuesPeriodStatus.closed => 'KAPALI',
    };

    SpTone stateTone(DuesPeriodStatus status) => switch (status) {
      DuesPeriodStatus.draft => SpTone.warning,
      DuesPeriodStatus.active => SpTone.success,
      DuesPeriodStatus.closed => SpTone.neutral,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Aidat dönemi durumları',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            ...controller.duesPeriods.map(
              (period) => Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(period.periodName),
                          const SizedBox(height: 2),
                          Text(
                            period.accrualProgressLabel,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    testId(
                      'period_status_${period.id}',
                      SpStatusBadge(
                        label: stateLabel(period.periodStatus),
                        tone: stateTone(period.periodStatus),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          _buildPeriodActionButton(
                            id: 'period_action_accrue_${period.id}',
                            label: period.accrualActionLabel,
                            enabled: period.canAccrue,
                            onPressed: () {
                              controller.setSelectedDuesMonth(
                                period.periodName,
                              );
                              showAccrueDuesDialog(context, controller);
                            },
                          ),
                          _buildPeriodActionButton(
                            id: 'period_action_close_${period.id}',
                            label: 'Dönemi kapat',
                            enabled:
                                period.periodStatus == DuesPeriodStatus.active,
                            onPressed: () =>
                                _closeBillingPeriod(context, period),
                          ),
                          _buildPeriodActionButton(
                            id: 'period_action_reopen_${period.id}',
                            label: 'Yeniden açma iste',
                            enabled:
                                period.periodStatus == DuesPeriodStatus.closed,
                            onPressed: () =>
                                _requestBillingPeriodReopen(context, period),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPeriodActionButton({
    required String id,
    required String label,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    return testId(
      id,
      OutlinedButton(
        key: Key(id),
        onPressed: enabled ? onPressed : null,
        child: Text(label),
      ),
      label: label,
      enabled: enabled,
      button: true,
      onTap: enabled ? onPressed : null,
    );
  }

  Future<void> _closeBillingPeriod(
    BuildContext context,
    DuesPeriodItem period,
  ) async {
    final confirmed = await showSpConfirmDialog(
      context,
      title: 'Aidat dönemini kapat',
      message:
          '${period.periodName} dönemi kapatılsın mı? Kapanış anlık finansal özeti sabitler.',
      confirmLabel: 'Dönemi kapat',
      confirmKey: 'period_close_confirm_${period.id}',
    );
    if (!confirmed || !context.mounted) return;
    final succeeded = await controller.closeDuesPeriod(period.id);
    if (!context.mounted) return;
    if (succeeded) {
      SpToast.success(context, '${period.periodName} dönemi kapatıldı.');
    } else {
      SpToast.error(
        context,
        'Aidat dönemi kapatılamadı. Lütfen yeniden deneyin.',
      );
    }
  }

  Future<void> _requestBillingPeriodReopen(
    BuildContext context,
    DuesPeriodItem period,
  ) async {
    final reason = await showSpPage<String>(
      context: context,
      builder: (_) => _ReopenReasonPage(periodId: period.id),
    );
    if (reason == null || !context.mounted) return;
    final succeeded = await controller.requestDuesPeriodReopen(
      period.id,
      reason,
    );
    if (!context.mounted) return;
    if (succeeded) {
      SpToast.success(
        context,
        'Yeniden açma isteği ikinci yöneticiye gönderildi.',
      );
    } else {
      SpToast.error(
        context,
        'Yeniden açma isteği gönderilemedi. Lütfen yeniden deneyin.',
      );
    }
  }
}

/// Owns the reason controller for the lifetime of the page route, so it is
/// disposed only after the exit transition finished. Disposing it from the
/// caller right after `pop` leaves the still-mounted `TextFormField` listening
/// to a disposed controller (`_dependents.isEmpty` assertion).
class _ReopenReasonPage extends StatefulWidget {
  const _ReopenReasonPage({required this.periodId});

  final String periodId;

  @override
  State<_ReopenReasonPage> createState() => _ReopenReasonPageState();
}

class _ReopenReasonPageState extends State<_ReopenReasonPage> {
  final _reasonController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SpAlertPage(
      title: const Text('Dönemi yeniden açma isteği'),
      content: Form(
        key: _formKey,
        child: testId(
          'period_reopen_reason_${widget.periodId}',
          TextFormField(
            textInputAction: TextInputAction.newline,
            key: Key('period_reopen_reason_${widget.periodId}'),
            controller: _reasonController,
            autofocus: true,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'İstek nedeni',
              border: OutlineInputBorder(),
            ),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Lütfen bir neden yazın.'
                : null,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
        testId(
          'period_reopen_submit_${widget.periodId}',
          ElevatedButton(
            onPressed: () {
              if (_formKey.currentState!.validate()) {
                Navigator.of(context).pop(_reasonController.text.trim());
              }
            },
            child: const Text('İstek gönder'),
          ),
        ),
      ],
    );
  }
}
