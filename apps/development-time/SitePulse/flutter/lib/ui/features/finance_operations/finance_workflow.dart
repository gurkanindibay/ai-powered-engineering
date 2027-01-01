import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/testing/test_id.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';

import '../../payments/finance/finance_workflow.dart'
    show financeDate, financeDateText;

extension FinanceRecordPresentation on FinanceRecord {
  int get id => this['id'] as int;
  String text(String key) => this[key]?.toString() ?? '';
  String money(String key) => formatTry(readDecimal(this, key));
  FinanceRecord record(String key) => this[key] as FinanceRecord;
  List<FinanceRecord> rows(String key) =>
      (this[key] as List).cast<FinanceRecord>();
}

Widget financeAction(String id, String label, VoidCallback? onPressed) =>
    testId(
      id,
      OutlinedButton(
        key: ValueKey(id),
        onPressed: onPressed,
        child: Text(label),
      ),
    );

Widget financeActions(List<Widget> actions) =>
    Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: actions);

Widget financeRows(
  List<Widget> rows,
  String emptyMessage, {
  String emptyHint = 'Yeni kayıtlar burada görünür.',
}) => rows.isEmpty
    ? SpGuidanceCard(
        icon: Icons.inbox_outlined,
        title: emptyMessage,
        message: emptyHint,
      )
    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);

Future<void> showFinanceWorkflow<T>(
  BuildContext context, {
  required String title,
  required Future<T> Function() load,
  required Widget Function(BuildContext, T, VoidCallback) build,
}) => AppFullscreenPage.push<void>(
  context: context,
  builder: (_) => _Workflow<T>(title: title, load: load, content: build),
);

class _Workflow<T> extends StatefulWidget {
  const _Workflow({
    required this.title,
    required this.load,
    required this.content,
  });

  final String title;
  final Future<T> Function() load;
  final Widget Function(BuildContext, T, VoidCallback) content;

  @override
  State<_Workflow<T>> createState() => _WorkflowState<T>();
}

class _WorkflowState<T> extends State<_Workflow<T>> {
  late Future<T> _data = widget.load();

  void _reload() {
    if (!mounted) return;
    final data = widget.load();
    setState(() {
      _data = data;
    });
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: widget.title,
    child: FutureBuilder<T>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Column(
            children: [
              Text(AppStrings.userErrorMessage(snapshot.error!)),
              financeAction('finance_ops_retry', 'Tekrar dene', _reload),
            ],
          );
        }
        return widget.content(context, snapshot.requireData, _reload);
      },
    ),
  );
}

enum FinanceFieldKind {
  text,
  multiline,
  money,
  decimal,
  integer,
  percent,
  date,
  month,
  dateTime,
  password,
  taxId,
}

class FinanceField {
  const FinanceField(
    this.name,
    this.label, {
    this.kind = FinanceFieldKind.text,
    this.optional = false,
    this.initial = '',
    this.options = const {},
    this.subtitles = const {},
    this.searchable = false,
    this.helper,
    this.atLeast,
    this.atLeastMessage,
    this.valueFrom,
  });

  final String name;
  final String label;
  final FinanceFieldKind kind;
  final bool optional;
  final String initial;
  final Map<String, String> options;
  final Map<String, String> subtitles;

  /// A choice field with a search box, even when [options] is empty.
  final bool searchable;
  final String? helper;

  /// Name of a decimal or date field whose value this one must not be lower than.
  final String? atLeast;
  final String? atLeastMessage;

  /// Optional value derived from the other typed fields until edited by hand.
  final String? Function(Map<String, String> values)? valueFrom;
}

/// Live detail built from the valid typed values; `null` hides it.
typedef FinanceBreakdown = Widget? Function(FinanceRecord values);

/// Live summary of the typed texts, keyed by field name; `null` hides it.
typedef FinancePreview = String? Function(Map<String, String> texts);

/// A server refusal as messages keyed by field name; empty if unrecognised.
typedef FinanceFieldErrors = Map<String, String> Function(Object error);

Future<bool> showFinanceForm(
  BuildContext context, {
  required String title,
  required List<FinanceField> fields,
  required Future<void> Function(FinanceRecord) save,
  FinancePreview? preview,
  FinanceBreakdown? breakdown,
  String submitLabel = 'Devam et',
  FinanceFieldErrors? fieldErrors,
}) async =>
    await AppFullscreenPage.push<bool>(
      context: context,
      builder: (_) => _FinanceForm(
        title: title,
        fields: fields,
        save: save,
        preview: preview,
        breakdown: breakdown,
        submitLabel: submitLabel,
        fieldErrors: fieldErrors,
      ),
    ) ??
    false;

class _FinanceForm extends StatefulWidget {
  const _FinanceForm({
    required this.title,
    required this.fields,
    required this.save,
    this.preview,
    this.breakdown,
    required this.submitLabel,
    this.fieldErrors,
  });

  final String submitLabel;
  final FinanceFieldErrors? fieldErrors;
  final FinanceBreakdown? breakdown;
  final String title;
  final List<FinanceField> fields;
  final Future<void> Function(FinanceRecord) save;
  final FinancePreview? preview;

  @override
  State<_FinanceForm> createState() => _FinanceFormState();
}

class _FinanceFormState extends State<_FinanceForm> {
  final _form = GlobalKey<FormState>(); // testid-lint: ignore
  late final _inputs = {
    for (final field in widget.fields)
      field.name: TextEditingController(
        text: field.kind == FinanceFieldKind.date
            ? _turkishDate(field.initial)
            : field.initial,
      ),
  };
  bool _busy = false;
  bool _errorShown = false;
  final _serverErrors = <String, String>{};
  final Map<String, String> _autoFilled = {};

  Map<String, String> get _typedValues => {
    for (final input in _inputs.entries) input.key: input.value.text.trim(),
  };

  void _refreshDerived() {
    for (final field in widget.fields) {
      final derive = field.valueFrom;
      if (derive == null) continue;
      final input = _inputs[field.name]!;
      final current = input.text.trim();
      final auto = _autoFilled[field.name] ?? '';
      if (current.isNotEmpty && current != auto) continue;
      final next = derive(_typedValues) ?? '';
      if (input.text != next) {
        input.text = next;
        if (next.isNotEmpty) {
          _autoFilled[field.name] = next;
        } else {
          _autoFilled.remove(field.name);
        }
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _refreshDerived();
  }

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  /// Shows a server `yyyy-mm-dd` value the way people type it.
  static String _turkishDate(String text) {
    final date = financeDate(text);
    return date == null ? text : financeDateText(date);
  }

  /// The wire form of a typed `GG.AA.YYYY` or `YYYY-AA-GG` date.
  static String? _isoDate(String text) =>
      financeDate(text)?.toIso8601String().substring(0, 10);

  DateTime? _localDateTime(String text) {
    final match = RegExp(r'^(\S+) (\d{2}):(\d{2})$').firstMatch(text);
    if (match == null) return null;
    final date = financeDate(match.group(1));
    final hour = int.parse(match.group(2)!);
    final minute = int.parse(match.group(3)!);
    if (date == null || hour > 23 || minute > 59) return null;
    return DateTime(date.year, date.month, date.day, hour, minute);
  }

  String? _percent(String text) {
    if (!RegExp(r'^\d+(?:[.,]\d{1,2})?$').hasMatch(text)) return null;
    final value = Decimal.parse(text.replaceAll(',', '.'));
    return value > Decimal.fromInt(100) ? null : value.toString();
  }

  Future<void> _pickDate(
    TextEditingController input, {
    bool month = false,
  }) async {
    final picked = await showDatePicker(
      context: context,
      initialDate:
          financeDate(month ? '${input.text.trim()}-01' : input.text.trim()) ??
          DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      // A month field keeps only the year and month of the picked day.
      input.text = month
          ? picked.toIso8601String().substring(0, 7)
          : financeDateText(picked);
      if (mounted) setState(() {});
    }
  }

  Future<void> _pickDateTime(TextEditingController input) async {
    final current = _localDateTime(input.text.trim()) ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null) return;
    String two(int value) => value.toString().padLeft(2, '0');
    input.text =
        '${financeDateText(date)} ${two(time.hour)}:${two(time.minute)}';
    if (mounted) setState(() {});
  }

  Object? _value(FinanceField field, String text) => switch (field.kind) {
    FinanceFieldKind.integer => int.tryParse(text),
    FinanceFieldKind.money => MoneyFormatter.tryParse(text)?.toString(),
    FinanceFieldKind.decimal =>
      RegExp(r'^\d+(?:[.,]\d+)?$').hasMatch(text)
          ? text.replaceAll(',', '.')
          : null,
    FinanceFieldKind.percent => _percent(text),
    FinanceFieldKind.date => _isoDate(text),
    FinanceFieldKind.month =>
      RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(text) ? text : null,
    FinanceFieldKind.dateTime => _localDateTime(
      text,
    )?.toUtc().toIso8601String(),
    _ => text,
  };

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    final body = <String, dynamic>{
      for (final field in widget.fields)
        if (_inputs[field.name]!.text.trim().isNotEmpty)
          field.name: _value(field, _inputs[field.name]!.text.trim()),
    };
    _dismissError();
    setState(() => _busy = true);
    try {
      await widget.save(body);
      if (mounted) {
        // An error from an earlier attempt must not outlive the success.
        ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (!mounted) return;
      final refused = widget.fieldErrors?.call(error) ?? const {};
      setState(() => _serverErrors.addAll(refused));
      _errorShown = true;
      SpToast.error(
        context,
        refused.isEmpty
            ? AppStrings.userErrorMessage(error)
            : refused.values.first,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Error toasts stay until dismissed, so one raised here would otherwise
  /// follow the user to the next screen.
  void _dismissError() {
    if (!_errorShown) return;
    _errorShown = false;
    ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
  }

  String? _belowFloor(FinanceField field, String text) {
    final floor = _inputs[field.atLeast]?.text.trim();
    if (floor == null) return null;
    final min = _value(field, floor) as String?;
    final value = _value(field, text) as String?;
    if (min == null || value == null) return null;
    // Validated dates are `YYYY-MM-DD`, which orders as text.
    final below = field.kind == FinanceFieldKind.date
        ? value.compareTo(min) < 0
        : Decimal.parse(value) < Decimal.parse(min);
    return below ? field.atLeastMessage : null;
  }

  Widget _buildInput(FinanceField field) {
    final input = _inputs[field.name]!;
    final decoration = InputDecoration(
      labelText: field.label,
      helperText:
          field.helper ??
          (field.kind == FinanceFieldKind.taxId ? '10/11 hane' : null),
      helperMaxLines: 3,
    );
    if (field.options.isNotEmpty || field.searchable) {
      return FormField<String>(
        initialValue: input.text.isEmpty ? null : input.text,
        validator: (value) =>
            value != null || field.optional ? null : 'Bir seçenek seçin.',
        builder: (state) => InkWell(
          onTap: _busy
              ? null
              : () async {
                  final choice = await showSpSelection(
                    context: context,
                    title: field.label,
                    options: field.options.keys.toList(),
                    labelOf: (value) => field.options[value]!,
                    selected: state.value,
                    idOf: (value) => 'finance_ops_${field.name}_$value',
                    searchable: field.searchable,
                    subtitleOf: field.subtitles.isEmpty
                        ? null
                        : (value) => field.subtitles[value] ?? '',
                  );
                  if (choice == null || !state.mounted) return;
                  input.text = choice;
                  state.didChange(choice);
                  _refreshDerived();
                  if (widget.preview != null || widget.breakdown != null) {
                    setState(() {});
                  }
                  // Clear the "choose an option" error at once.
                  if (state.hasError) state.validate();
                },
          child: InputDecorator(
            decoration: decoration.copyWith(
              errorText: state.errorText,
              suffixIcon: const Icon(Icons.chevron_right),
            ),
            child: Text(field.options[state.value] ?? 'Seçin'),
          ),
        ),
      );
    }
    if (field.kind == FinanceFieldKind.money) {
      return SpMoneyFormField(
        controller: input,
        decoration: decoration.copyWith(prefixText: '₺ '),
        required: !field.optional,
        enabled: !_busy,
        onAmountChanged: (_) => setState(() {}),
      );
    }
    return TextFormField(
      controller: input,
      maxLines: field.kind == FinanceFieldKind.multiline ? 4 : 1,
      enabled: !_busy,
      obscureText: field.kind == FinanceFieldKind.password,
      autocorrect: field.kind != FinanceFieldKind.password,
      enableSuggestions: field.kind != FinanceFieldKind.password,
      decoration:
          field.kind != FinanceFieldKind.date &&
              field.kind != FinanceFieldKind.month &&
              field.kind != FinanceFieldKind.dateTime
          ? decoration
          : decoration.copyWith(
              hintText: switch (field.kind) {
                FinanceFieldKind.month => 'YYYY-AA',
                FinanceFieldKind.dateTime => 'GG.AA.YYYY SS:dd',
                _ => 'GG.AA.YYYY',
              },
              // Stays visible after typing, unlike the hint (#1796).
              helperText:
                  field.helper ??
                  switch (field.kind) {
                    FinanceFieldKind.month => 'Biçim: YYYY-AA',
                    FinanceFieldKind.dateTime => 'Biçim: GG.AA.YYYY SS:dd',
                    _ => 'Biçim: GG.AA.YYYY',
                  },
              suffixIcon: testId(
                'finance_ops_${field.name}_calendar',
                IconButton(
                  key: ValueKey('finance_ops_${field.name}_calendar'),
                  tooltip: 'Takvimden seç',
                  icon: const Icon(Icons.calendar_today, size: 18),
                  onPressed: _busy
                      ? null
                      : () => field.kind == FinanceFieldKind.dateTime
                            ? _pickDateTime(input)
                            : _pickDate(
                                input,
                                month: field.kind == FinanceFieldKind.month,
                              ),
                ),
              ),
            ),
      forceErrorText: _serverErrors[field.name],
      onChanged: (_) {
        _refreshDerived();
        if (_serverErrors.remove(field.name) != null ||
            widget.preview != null ||
            widget.breakdown != null) {
          setState(() {});
        }
      },
      validator: (value) {
        final text = value?.trim() ?? '';
        if (field.kind == FinanceFieldKind.taxId) return validateTaxId(text);
        if (text.isEmpty) return field.optional ? null : 'Bu alan zorunludur.';
        if (_value(field, text) != null) return _belowFloor(field, text);
        return switch (field.kind) {
          FinanceFieldKind.percent => '0 ile 100 arasında bir değer girin.',
          FinanceFieldKind.date => 'Geçerli bir tarih girin (GG.AA.YYYY).',
          _ => 'Geçerli bir değer girin.',
        };
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _dismissError();
    },
    child: AppFullscreenPage(
      title: widget.title,
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          testId(
            'finance_ops_cancel',
            OutlinedButton(
              key: const ValueKey('finance_ops_cancel'),
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text(AppStrings.cancel),
            ),
          ),
          testId(
            'finance_ops_save',
            FilledButton(
              key: const ValueKey('finance_ops_save'),
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Kaydediliyor…' : widget.submitLabel),
            ),
          ),
        ],
      ),
      child: Form(
        key: _form,
        child: Column(
          children: [
            for (final field in widget.fields)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: testId(
                  'finance_ops_${field.name}',
                  KeyedSubtree(
                    key: ValueKey('finance_ops_${field.name}'),
                    child: _buildInput(field),
                  ),
                ),
              ),
            if (widget.preview?.call({
                  for (final input in _inputs.entries)
                    input.key: input.value.text.trim(),
                })
                case final summary?)
              testId(
                'finance_ops_preview',
                Text(summary, key: const ValueKey('finance_ops_preview')),
              ),
            ?widget.breakdown?.call({
              for (final field in widget.fields)
                if (_value(field, _inputs[field.name]!.text.trim())
                    case final value?
                    when _inputs[field.name]!.text.trim().isNotEmpty)
                  field.name: value,
            }),
          ],
        ),
      ),
    ),
  );
}

Future<void> openFinanceForm(
  BuildContext context,
  VoidCallback reload, {
  required String title,
  required List<FinanceField> fields,
  required Future<void> Function(FinanceRecord) save,
  FinancePreview? preview,
  FinanceBreakdown? breakdown,
  String submitLabel = 'Devam et',
  FinanceFieldErrors? fieldErrors,
}) async {
  if (await showFinanceForm(
    context,
    title: title,
    fields: fields,
    save: save,
    preview: preview,
    breakdown: breakdown,
    submitLabel: submitLabel,
    fieldErrors: fieldErrors,
  )) {
    if (context.mounted) reload();
  }
}
