import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';

/// Result of reading an amount typed by the user.
///
/// Keeps "empty", "not an amount" and "a valid zero" distinct so callers never
/// mistake bad input for `Decimal.zero`.
class MoneyInput {
  final String text;
  final Decimal? amount;

  const MoneyInput._(this.text, this.amount);

  /// Parses [text] with [MoneyFormatter.tryParse], the single parsing rule
  /// for typed amounts (`1.423,33`, `1423,33`, `1423.33`, `₺1.423`).
  factory MoneyInput.parse(String text) => MoneyInput._(text, MoneyFormatter.tryParse(text));

  bool get isEmpty => text.trim().isEmpty;
  bool get isValid => amount != null;

  /// More than two fractional digits cannot be represented in kuruş.
  bool get hasSubKurusDigits => (amount?.scale ?? 0) > 2;
}

/// Standard validation messages for [validateMoneyInput].
class MoneyInputMessages {
  static const required = 'Tutar zorunludur';
  static const invalid = 'Geçerli bir tutar girin';
  static const positive = 'Tutar sıfırdan büyük olmalıdır';
  static const scale = 'Tutar en fazla 2 kuruş hanesi içerebilir';
}

/// Shared validation for amount text. Returns an error message or `null`.
///
/// Business limits (maximum payable amount, allocation rules) stay with the
/// caller and can be layered on through [extra].
String? validateMoneyInput(
  String? text, {
  bool required = true,
  bool positive = true,
  String? Function(Decimal amount)? extra,
  String requiredMessage = MoneyInputMessages.required,
  String invalidMessage = MoneyInputMessages.invalid,
}) {
  final input = MoneyInput.parse(text ?? '');
  if (input.isEmpty) return required ? requiredMessage : null;
  final amount = input.amount;
  if (amount == null) return invalidMessage;
  if (input.hasSubKurusDigits) return MoneyInputMessages.scale;
  if (positive && amount <= Decimal.zero) return MoneyInputMessages.positive;
  return extra?.call(amount);
}

/// Characters a user may type into an amount field (opt-in through
/// [SpMoneyFormField.restrictInput]).
final moneyInputFormatter = FilteringTextInputFormatter.allow(RegExp(r'[0-9.,₺ -]'));

/// A [TextFormField] for Turkish Lira amounts.
///
/// Parses with [MoneyFormatter.tryParse], reports the parsed value through
/// [onAmountChanged] (`null` while the text is empty or not an amount), and
/// never reformats while the user types. When the field loses focus a valid
/// amount is shown with Turkish thousands separators and two kuruş digits.
/// Money never passes through `double`.
class SpMoneyFormField extends StatefulWidget {
  final TextEditingController? controller;
  final InputDecoration decoration;
  final bool required;
  final bool positive;
  final String? Function(Decimal amount)? extraValidator;
  final ValueChanged<Decimal?>? onAmountChanged;
  final TextStyle? style;
  final bool autofocus;
  final bool enabled;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onFieldSubmitted;
  final AutovalidateMode? autovalidateMode;
  final String requiredMessage;
  final String invalidMessage;

  /// Drops characters that can never be part of an amount while typing.
  /// Off by default so pasted text is validated (and reported) rather than
  /// silently stripped.
  final bool restrictInput;

  const SpMoneyFormField({
    super.key,
    this.controller,
    this.decoration = const InputDecoration(),
    this.required = true,
    this.positive = true,
    this.extraValidator,
    this.onAmountChanged,
    this.style,
    this.autofocus = false,
    this.enabled = true,
    this.textInputAction,
    this.onFieldSubmitted,
    this.autovalidateMode,
    this.requiredMessage = MoneyInputMessages.required,
    this.invalidMessage = MoneyInputMessages.invalid,
    this.restrictInput = false,
  });

  @override
  State<SpMoneyFormField> createState() => _SpMoneyFormFieldState();
}

class _SpMoneyFormFieldState extends State<SpMoneyFormField> {
  late TextEditingController _controller;
  late bool _ownsController;
  final FocusNode _focusNode = FocusNode();
  bool _hadFocus = false;

  @override
  void initState() {
    super.initState();
    _adoptController(widget.controller);
    _focusNode.addListener(_onFocusChanged);
  }

  void _adoptController(TextEditingController? controller) {
    if (controller == null) {
      _controller = TextEditingController();
      _ownsController = true;
    } else {
      _controller = controller;
      _ownsController = false;
    }
  }

  @override
  void didUpdateWidget(covariant SpMoneyFormField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      final previous = _controller;
      final owned = _ownsController;
      _adoptController(widget.controller);
      if (owned) previous.dispose();
    }
  }

  void _onFocusChanged() {
    final hasFocus = _focusNode.hasFocus;
    if (_hadFocus && !hasFocus) _formatOnBlur();
    _hadFocus = hasFocus;
  }

  void _formatOnBlur() {
    final input = MoneyInput.parse(_controller.text);
    final amount = input.amount;
    if (amount == null || input.hasSubKurusDigits) return;
    final formatted = MoneyFormatter.formatPlain(amount);
    if (_controller.text == formatted) return;
    _controller.value = _controller.value.copyWith(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
      composing: TextRange.empty,
    );
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: _controller,
      focusNode: _focusNode,
      decoration: widget.decoration,
      style: widget.style,
      autofocus: widget.autofocus,
      enabled: widget.enabled,
      textInputAction: widget.textInputAction,
      onFieldSubmitted: widget.onFieldSubmitted,
      autovalidateMode: widget.autovalidateMode,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: widget.restrictInput ? [moneyInputFormatter] : null,
      validator: (v) => validateMoneyInput(
        v,
        required: widget.required,
        positive: widget.positive,
        extra: widget.extraValidator,
        requiredMessage: widget.requiredMessage,
        invalidMessage: widget.invalidMessage,
      ),
      onChanged: widget.onAmountChanged == null
          ? null
          : (v) => widget.onAmountChanged!(MoneyInput.parse(v).amount),
    );
  }
}
