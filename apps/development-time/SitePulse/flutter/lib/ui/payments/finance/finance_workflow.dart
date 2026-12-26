import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../../l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import '../../components/app_fullscreen_page.dart';
import '../../components/sp_dialog_pages.dart';
import '../../components/step_up_prompt.dart';
import '../../design_system/sp_feedback.dart';

Future<T?> openFinancePage<T>(
  BuildContext context,
  String title,
  Widget child,
) => AppFullscreenPage.push<T>(
  context: context,
  builder: (context) => AppFullscreenPage(
    title: title,
    leading: IconButton(
      icon: Icon(
        Icons.arrow_back_ios_new_rounded,
        color: AppColors.textPrimary(context),
        size: 20,
      ),
      tooltip: AppStrings.back,
      onPressed: () => Navigator.maybePop(context),
    ),
    child: child,
  ),
);

class FinanceActionButton extends StatelessWidget {
  const FinanceActionButton({
    super.key,
    required this.id,
    required this.label,
    required this.onPressed,
  });

  final String id;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => testId(
    id,
    OutlinedButton(key: Key(id), onPressed: onPressed, child: Text(label)),
  );
}

class FinanceDataPanel<T> extends StatefulWidget {
  const FinanceDataPanel({
    super.key,
    required this.load,
    required this.builder,
  });

  final Future<T> Function() load;
  final Widget Function(BuildContext, T, VoidCallback reload) builder;

  @override
  State<FinanceDataPanel<T>> createState() => _FinanceDataPanelState<T>();
}

class _FinanceDataPanelState<T> extends State<FinanceDataPanel<T>> {
  late Future<T> _future = widget.load();

  void _reload() {
    final future = widget.load();
    setState(() {
      _future = future;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _future,
    builder: (_, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SpGuidanceCard(
              icon: Icons.error_outline,
              title: 'Veri alınamadı',
              message: AppStrings.userErrorMessage(snapshot.error),
              tone: SpTone.danger,
            ),
            TextButton(onPressed: _reload, child: const Text('Tekrar dene')),
          ],
        );
      }
      return widget.builder(context, snapshot.requireData, _reload);
    },
  );
}

class FinanceForm extends StatefulWidget {
  const FinanceForm({
    super.key,
    required this.children,
    required this.submit,
    this.successMessage = 'Kaydedildi.',
    this.submitLabel = 'Kaydet',
  });

  final List<Widget> children;
  final Future<void> Function() submit;
  final String successMessage;
  final String submitLabel;

  @override
  State<FinanceForm> createState() => _FinanceFormState();
}

class _FinanceFormState extends State<FinanceForm> {
  final _form = GlobalKey<FormState>(); // testid-lint: ignore
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final submit = widget.submit;
      try {
        await submit();
      } on ApiException catch (error) {
        if (error.code != 'STEP_UP_REQUIRED') rethrow;
        if (!mounted) return;
        final verified = await showStepUpPrompt(
          context,
          reason: 'İşlemi tamamlamak için şifrenizi doğrulayın.',
        );
        if (!verified || !mounted) return;
        await submit();
      }
      if (!mounted) return;
      SpToast.success(context, widget.successMessage);
      Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AbsorbPointer(
            absorbing: _busy,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.md,
              children: widget.children,
            ),
          ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: SpGuidanceCard(
                icon: Icons.error_outline,
                title: 'İşlem tamamlanamadı',
                message: error,
                tone: SpTone.danger,
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          if (_busy)
            const LinearProgressIndicator()
          else
            FinanceActionButton(
              id: 'finance_form_submit',
              label: widget.submitLabel,
              onPressed: _submit,
            ),
        ],
      ),
    ),
  );
}

class FinanceSelectionField<T> extends StatelessWidget {
  const FinanceSelectionField({
    super.key,
    required this.label,
    required this.options,
    required this.labelOf,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<T> options;
  final String Function(T) labelOf;
  final T? value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => FormField<T>(
    initialValue: value,
    validator: (value) => value == null ? 'Seçim yapın.' : null,
    builder: (field) => InputDecorator(
      decoration: InputDecoration(labelText: label, errorText: field.errorText),
      child: TextButton(
        onPressed: options.isEmpty
            ? null
            : () async {
                final choice = await showSpSelection(
                  context: context,
                  title: label,
                  options: options,
                  selected: value,
                  labelOf: labelOf,
                );
                if (choice == null || !context.mounted) return;
                field.didChange(choice);
                onChanged(choice);
              },
        child: Text(value == null ? 'Seç' : labelOf(value as T)),
      ),
    ),
  );
}

String? optionalText(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

String? requiredText(String? value, [int minLength = 1]) =>
    (value?.trim().length ?? 0) < minLength ? 'Bu alanı doldurun.' : null;

/// `19.11.2026`, the form finance screens show and the date picker writes.
String financeDateText(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}.'
    '${date.month.toString().padLeft(2, '0')}.${date.year}';

/// Reads `GG.AA.YYYY` or `YYYY-AA-GG`; null for anything else.
DateTime? financeDate(String? text) {
  final value = text?.trim() ?? '';
  final turkish = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4})$').firstMatch(value);
  final iso = turkish == null
      ? value
      : '${turkish.group(3)}-${turkish.group(2)}-${turkish.group(1)}';
  final date = DateTime.tryParse(iso);
  return date?.toIso8601String().split('T').first == iso ? date : null;
}

class FinanceDateField extends StatelessWidget {
  const FinanceDateField({
    super.key,
    required this.controller,
    required this.label,
    this.required = false,
  });

  final TextEditingController controller;
  final String label;
  final bool required;

  Future<void> _pick(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: financeDate(controller.text) ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) controller.text = financeDateText(picked);
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    decoration: InputDecoration(
      labelText: required ? '$label *' : label,
      hintText: 'GG.AA.YYYY',
      // Stays visible after typing, unlike the hint (#1832).
      helperText: 'Biçim: GG.AA.YYYY',
      suffixIcon: IconButton(
        tooltip: '$label seç',
        icon: const Icon(Icons.calendar_today, size: 18),
        onPressed: () => _pick(context),
      ),
    ),
    keyboardType: TextInputType.datetime,
    validator: (value) {
      if (!required && optionalText(value) == null) return null;
      return financeDate(value) == null
          ? 'Geçerli bir tarih girin (GG.AA.YYYY).'
          : null;
    },
  );
}

/// Empty-state copy for viewers who cannot create the record themselves.
const managerAddsRecords = 'Bu kayıtlar site yöneticisi tarafından eklenir.';
