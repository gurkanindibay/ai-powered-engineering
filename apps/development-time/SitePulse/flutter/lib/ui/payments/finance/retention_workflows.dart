import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../../../l10n/app_strings.dart';
import '../../components/app_fullscreen_page.dart';
import '../../design_system/sp_feedback.dart';
import 'finance_workflow.dart';

const _categories = {
  'FINANCIAL_RECORDS': 'Finansal kayıtlar',
  'ACCESS_LOG': 'Erişim kayıtları',
  'NOTIFICATIONS': 'Bildirimler',
  'SENDER_IBANS': 'Gönderen IBAN bilgileri',
  'STATEMENTS': 'Hesap ekstreleri',
};

class RetentionWorkflowButton extends StatelessWidget {
  const RetentionWorkflowButton({super.key, required this.repository});

  final PaymentsPhase3Repository repository;

  @override
  Widget build(BuildContext context) => FinanceActionButton(
    id: 'finance_kvkk_retention',
    label: 'Saklama politikası',
    onPressed: () => openFinancePage<void>(
      context,
      'Saklama politikası',
      _RetentionReview(repository: repository),
    ),
  );
}

class _RetentionReview extends StatefulWidget {
  const _RetentionReview({required this.repository});
  final PaymentsPhase3Repository repository;

  @override
  State<_RetentionReview> createState() => _RetentionReviewState();
}

class _RetentionReviewState extends State<_RetentionReview> {
  int? _purged;
  bool _purging = false;

  Future<void> _purge(BuildContext context, VoidCallback reload) async {
    final confirmed = await AppFullscreenPage.pushConfirmation(
      context: context,
      title: 'Süresi dolan kayıtları temizle',
      message: 'Süresi dolmuş ve temizlenebilir olarak gösterilen kişisel veriler kalıcı olarak silinir.',
      confirmLabel: 'Kalıcı olarak temizle',
      confirmId: 'finance_retention_confirm_purge',
    );
    if (confirmed != true || !context.mounted) return;
    setState(() => _purging = true);
    try {
      final result = await widget.repository.purgeRetention();
      if (!context.mounted || !mounted) return;
      setState(() => _purged = result.purged);
      reload();
    } catch (error) {
      if (context.mounted)
        SpToast.error(context, AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _purging = false);
    }
  }

  @override
  Widget build(BuildContext context) => FinanceDataPanel(
    load: widget.repository.retentionReview,
    builder: (context, review, reload) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.sm,
      children: [
        if (_purged case final count?) Text('$count kayıt temizlendi.'),
        if (review.rows.isEmpty) const Text('Saklama kategorisi yok.'),
        for (final category in review.rows)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(_categories[category.category] ?? category.category),
            subtitle: Text(
              '${category.months} ay · ${category.expired} süresi dolmuş · '
              '${category.purgeable ? 'Temizlenebilir' : 'İnceleme gerekli'}',
            ),
            trailing: IconButton(
              tooltip: 'Süreyi düzenle',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _purging
                  ? null
                  : () async {
                      final saved = await openFinancePage<bool>(
                        context,
                        _categories[category.category] ?? category.category,
                        _RetentionForm(
                          repository: widget.repository,
                          category: category,
                        ),
                      );
                      if (saved == true && context.mounted) reload();
                    },
            ),
          ),
        if (_purging) const LinearProgressIndicator(),
        FinanceActionButton(
          id: 'finance_retention_purge',
          label: 'Süresi dolan kayıtları temizle',
          onPressed:
              !_purging &&
                  review.rows.any((row) => row.purgeable && row.expired > 0)
              ? () => _purge(context, reload)
              : null,
        ),
      ],
    ),
  );
}

class _RetentionForm extends StatefulWidget {
  const _RetentionForm({required this.repository, required this.category});
  final PaymentsPhase3Repository repository;
  final RetentionCategory category;

  @override
  State<_RetentionForm> createState() => _RetentionFormState();
}

class _RetentionFormState extends State<_RetentionForm> {
  late final _months = TextEditingController(text: '${widget.category.months}');

  @override
  void dispose() {
    _months.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final minMonths = switch (widget.category.category) {
      // Keep aligned with the minimum in backend/src/services/kvkk_service.rs.
      'FINANCIAL_RECORDS' || 'STATEMENTS' => 120,
      _ => 1,
    };
    return FinanceForm(
      submit: () => widget.repository.setRetentionMonths(
        widget.category.category,
        int.parse(_months.text.trim()),
      ),
      children: [
        TextFormField(
          controller: _months,
          decoration: const InputDecoration(labelText: 'Saklama süresi (ay)'),
          keyboardType: TextInputType.number,
          validator: (value) {
            final months = int.tryParse(value?.trim() ?? '');
            return months == null || months < minMonths || months > 600
                ? '$minMonths–600 arası ay girin.'
                : null;
          },
        ),
      ],
    );
  }
}
