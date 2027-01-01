import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/l10n/presubmit_strings.dart';
import 'package:sitepulse/testing/test_id.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';

/// Enter readings for several units in a single period.
class HeatReadingsPage extends StatefulWidget {
  final Map<String, String> units;
  final Map<String, FinanceRecord> existingReadings;
  final Future<void> Function(List<FinanceRecord>) save;

  /// The last period's closing index for each unit, used when this period has
  /// no saved previous reading yet.
  final Map<String, String> previousReadings;

  /// False for the equal split key, which does not use area weights.
  final bool showAreaWeight;

  const HeatReadingsPage({
    super.key,
    required this.units,
    required this.save,
    this.existingReadings = const {},
    this.previousReadings = const {},
    this.showAreaWeight = true,
  });

  @override
  State<HeatReadingsPage> createState() => _HeatReadingsPageState();
}

class _ReadingDraft {
  _ReadingDraft(FinanceRecord? existing, String? previousFromLastPeriod)
    : initialPrevious =
          existing?['previous_reading']?.toString() ??
          previousFromLastPeriod ??
          '',
      initialCurrent = existing?['current_reading']?.toString() ?? '',
      initialWeight = existing?['area_weight']?.toString() ?? '' {
    previous.text = initialPrevious;
    current.text = initialCurrent;
    weight.text = initialWeight;
  }

  final String initialPrevious;
  final String initialCurrent;
  final String initialWeight;
  final previous = TextEditingController();
  final current = TextEditingController();
  final weight = TextEditingController();

  bool get entered =>
      previous.text.trim() != initialPrevious ||
      current.text.trim() != initialCurrent ||
      weight.text.trim() != initialWeight;

  void dispose() {
    previous.dispose();
    current.dispose();
    weight.dispose();
  }
}

Decimal? _reading(String text) {
  final value = text.trim();
  // The reading columns use NUMERIC(15,3).
  if (!RegExp(r'^\d{1,12}(?:[.,]\d{1,3})?$').hasMatch(value)) return null;
  return Decimal.parse(value.replaceAll(',', '.'));
}

class _HeatReadingsPageState extends State<HeatReadingsPage> {
  final _form = GlobalKey<FormState>(); // testid-lint: ignore
  late final _drafts = {
    for (final id in widget.units.keys)
      id: _ReadingDraft(
        widget.existingReadings[id],
        widget.previousReadings[id],
      ),
  };
  bool _saving = false;

  @override
  void dispose() {
    for (final draft in _drafts.values) {
      draft.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final readings = <FinanceRecord>[
      for (final entry in _drafts.entries)
        if (entry.value.entered)
          {
            'unit_id': entry.key,
            'previous_reading': _reading(entry.value.previous.text)!.toString(),
            'current_reading': _reading(entry.value.current.text)!.toString(),
            if (widget.showAreaWeight &&
                entry.value.weight.text.trim().isNotEmpty)
              'area_weight': int.parse(entry.value.weight.text.trim()),
          },
    ];
    if (readings.isEmpty) {
      SpToast.warning(context, PresubmitStrings.heatEnterReading);
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.save(readings);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted)
        SpToast.error(
          context,
          '${AppStrings.userErrorMessage(error)} ${PresubmitStrings.heatPartialSaveWarning}',
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: PresubmitStrings.heatReadingsTitle,
    bottomBar: AppFullscreenPage.buildBottomBar(
      context: context,
      children: [
        testId(
          'heat_readings_save',
          FilledButton(
            key: const Key('heat_readings_save'),
            onPressed: _saving ? null : _save,
            child: const Text(PresubmitStrings.heatReadingsSave),
          ),
        ),
      ],
    ),
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(PresubmitStrings.heatReadingsHint),
          for (final entry in _drafts.entries) ...[
            const SizedBox(height: 16),
            Text(
              widget.units[entry.key]!,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            testId(
              'heat_previous_${entry.key}',
              TextFormField(
                key: Key('heat_previous_${entry.key}'),
                controller: entry.value.previous,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: PresubmitStrings.heatPreviousReading,
                ),
                validator: (text) =>
                    !entry.value.entered || _reading(text ?? '') != null
                    ? null
                    : PresubmitStrings.heatInvalidPrevious,
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'heat_current_${entry.key}',
              TextFormField(
                key: Key('heat_current_${entry.key}'),
                controller: entry.value.current,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: PresubmitStrings.heatCurrentReading,
                ),
                validator: (text) {
                  if (!entry.value.entered) return null;
                  final current = _reading(text ?? '');
                  final previous = _reading(entry.value.previous.text);
                  if (current == null)
                    return PresubmitStrings.heatInvalidCurrent;
                  return previous != null && current < previous
                      ? PresubmitStrings.heatDecreasingReading
                      : null;
                },
              ),
            ),
            if (widget.showAreaWeight) ...[
              const SizedBox(height: 12),
              testId(
                'heat_weight_${entry.key}',
                TextFormField(
                  key: Key('heat_weight_${entry.key}'),
                  controller: entry.value.weight,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: PresubmitStrings.heatAreaWeight,
                  ),
                  validator: (text) {
                    final value = text?.trim() ?? '';
                    final weight = RegExp(r'^\d{1,10}$').hasMatch(value)
                        ? int.tryParse(value)
                        : null;
                    return value.isEmpty ||
                            (weight != null && weight <= 2147483647)
                        ? null
                        : PresubmitStrings.heatInvalidWeight;
                  },
                ),
              ),
            ],
          ],
        ],
      ),
    ),
  );
}
