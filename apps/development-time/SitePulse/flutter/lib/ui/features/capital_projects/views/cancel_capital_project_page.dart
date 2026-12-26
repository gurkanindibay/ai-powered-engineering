import '../../../../testing/test_id.dart';

import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'package:sitepulse/ui/design_system/sp_feedback.dart';

import '../../../components/app_fullscreen_page.dart';

/// Asks why a capital project is cancelled and shows the refusal, if any.
class CancelCapitalProjectPage extends StatefulWidget {
  final CapitalProjectItem project;

  /// Returns the error message, or null on success.
  final Future<String?> Function(String reason) cancelProject;

  const CancelCapitalProjectPage({
    super.key,
    required this.project,
    required this.cancelProject,
  });

  @override
  State<CancelCapitalProjectPage> createState() =>
      _CancelCapitalProjectPageState();
}

class _CancelCapitalProjectPageState extends State<CancelCapitalProjectPage> {
  final _reasonController = TextEditingController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      SpToast.error(context, 'İptal gerekçesi zorunludur.');
      return;
    }
    setState(() => _isSubmitting = true);
    final error = await widget.cancelProject(reason);
    if (!mounted) return;
    setState(() => _isSubmitting = false);
    if (error != null) {
      SpToast.error(context, error);
      return;
    }
    SpToast.success(context, 'Proje iptal edildi.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AppFullscreenPage(
      title: 'Projeyi İptal Et',
      subtitle: widget.project.title,
      icon: const Icon(Icons.block, color: AppColors.accentRed, size: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Tahakkuk etmiş borçlar önce iptal düzeltmesiyle geri alınmalıdır. '
            'Hakediş ödenmiş proje iptal edilemez.',
          ),
          const SizedBox(height: AppSpacing.md),
          testId(
            'input_capital_cancel_reason',
            TextFormField(
              key: const Key('input_capital_cancel_reason'),
              controller: _reasonController,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'İptal Gerekçesi *'),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          testId(
            'btn_submit_capital_cancel',
            FilledButton(
              key: const Key('btn_submit_capital_cancel'),
              onPressed: _isSubmitting ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.dangerFill,
              ),
              child: const Text('Projeyi İptal Et'),
            ),
          ),
        ],
      ),
    );
  }
}
