import 'dart:convert';

import 'package:flutter/material.dart';

import '../../testing/test_id.dart';
import '../dashboard/dashboard_controller.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';

/// Minimum length of a new password; mirrors the server's `MIN_PASSWORD_LENGTH`.
const int kMinPasswordLength = 10;

/// Current / new / confirm password fields with validation and a submit button.
///
/// Shared by the forced password change screen (temporary password, STORY-06-06)
/// and the voluntary change in the profile sheet. Automation ids are
/// `<idPrefix>_current`, `<idPrefix>_new`, `<idPrefix>_confirm` and [submitId].
class ChangePasswordForm extends StatefulWidget {
  final DashboardController controller;
  final String idPrefix;
  final String submitId;
  final String currentLabel;
  final String submitLabel;

  /// Called after the server accepted the new password.
  final VoidCallback? onChanged;

  const ChangePasswordForm({
    super.key,
    required this.controller,
    this.idPrefix = 'change_password',
    this.submitId = 'btn_submit_change_password',
    this.currentLabel = 'Mevcut Şifre',
    this.submitLabel = 'Şifreyi Güncelle',
    this.onChanged,
  });

  @override
  State<ChangePasswordForm> createState() => _ChangePasswordFormState();
}

class _ChangePasswordFormState extends State<ChangePasswordForm> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _submitting = false;
  bool _obscure = true;
  String? _error;

  /// The current password the server refused, to mark its field (#1873).
  String? _refusedCurrent;
  String? _refusedNew;
  String? _newError;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String? _validate() {
    final current = _current.text.trim();
    final next = _new.text.trim();
    if (current.isEmpty || next.isEmpty || _confirm.text.trim().isEmpty) {
      return 'Lütfen tüm alanları eksiksiz doldurunuz.';
    }
    if (next != _confirm.text.trim()) return 'Yeni şifreler birbiriyle uyuşmuyor.';
    if (next.runes.length < kMinPasswordLength) return 'Yeni şifre en az $kMinPasswordLength karakter olmalıdır.';
    if (next == current) return 'Yeni şifre mevcut şifreden farklı olmalıdır.';
    return null;
  }

  String? _validateCurrent(String? value) {
    final current = (value ?? '').trim();
    if (current.isEmpty) return 'Mevcut şifrenizi girin.';
    return current == _refusedCurrent ? '${widget.currentLabel} yanlış.' : null;
  }

  String? _validateNew(String? value) {
    final next = (value ?? '').trim();
    if (utf8.encode(next).length > 1024) return 'Şifre çok uzun.';
    if (next.runes.length < kMinPasswordLength) return 'En az $kMinPasswordLength karakter girin.';
    if (next == _current.text.trim()) return 'Mevcut şifreden farklı bir şifre girin.';
    if (next == _refusedNew) return _newError;

    // Give immediate guidance using the identity already available in the session.
    // The server still checks the account and its complete password policy.
    // The backend's fold_turkish also removes these decomposed combining marks.
    String fold(String text) => foldTurkish(text.trim())
        .replaceAll(RegExp('[\u0306\u0308\u0327]'), '');
    final folded = fold(next);
    final email = fold(widget.controller.userSession.email);
    final name = fold(widget.controller.userSession.fullName);
    final local = email.split('@').first;
    if ((email.isNotEmpty && folded == email) ||
        (local.isNotEmpty && folded == local) ||
        (name.isNotEmpty && folded == name)) {
      return 'Şifre e-posta adresiniz veya adınızla aynı olamaz.';
    }
    if (_isPredictable(folded)) {
      return 'Şifre çok kolay tahmin edilebilir. Tekrar eden veya sıralı karakterler kullanmayın.';
    }
    return null;
  }

  bool _isPredictable(String value) {
    final chars = value.runes.toList();
    for (var unit = 1; unit <= chars.length ~/ 2; unit++) {
      if (List.generate(chars.length - unit, (i) => i + unit)
          .every((i) => chars[i] == chars[i - unit])) return true;
    }
    bool follows(int step) {
      for (var i = 1; i < chars.length; i++) {
        final a = chars[i - 1];
        final b = chars[i];
        final digits = a >= 48 && a <= 57 && b >= 48 && b <= 57;
        if (digits ? (b - a - step) % 10 != 0 : b - a != step) return false;
      }
      return true;
    }
    return follows(1) || follows(-1);
  }

  String? _validateConfirm(String? value) =>
      (value ?? '').trim() == _new.text.trim() ? null : 'Tekrar, yeni şifreyle aynı olmalı.';

  Future<void> _submit() async {
    final invalid = _validate();
    if (invalid != null) {
      _formKey.currentState!.validate();
      setState(() => _error = invalid);
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final ok = await widget.controller.changePassword(
      email: widget.controller.userSession.email,
      currentPassword: _current.text.trim(),
      newPassword: _new.text.trim(),
    );
    if (!mounted) return;
    if (ok) {
      widget.onChanged?.call();
      // The parent may already be gone (the router leaves the forced screen).
      if (mounted) setState(() => _submitting = false);
    } else {
      setState(() {
        _submitting = false;
        _error = widget.controller.passwordChangeError ?? 'Şifre güncellenemedi.';
        // Mirrors the server's WRONG_CURRENT_PASSWORD message.
        if (_error!.contains('Mevcut şifre yanlış')) {
          _refusedCurrent = _current.text.trim();
          _error = null;
        } else if (_passwordPolicyErrors.contains(_error)) {
          _refusedNew = _new.text.trim();
          _newError = _error;
          _error = null;
        }
      });
    }
  }

  static const _passwordPolicyErrors = {
    'Şifre çok uzun.',
    'Şifre en az 10 karakter olmalı.',
    'Şifre e-posta adresiniz veya adınızla aynı olamaz.',
    'Şifre çok yaygın. Tahmin edilmesi daha zor bir şifre seçin.',
    'Şifre çok kolay tahmin edilebilir. Tekrar eden veya sıralı karakterler kullanmayın.',
  };

  Widget _field(
    String id,
    TextEditingController controller,
    String label, {
    required TextInputAction action,
    required FormFieldValidator<String> validator,
    String? helperText,
  }) {
    return testId(id, TextFormField(
      key: Key(id),
      controller: controller,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: validator,
      obscureText: _obscure,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: action,
      onFieldSubmitted: action == TextInputAction.done ? (_) => _submitting ? null : _submit() : null,
      // Rebuild on every edit: that re-validates the other fields the user has
      // touched, so the repeat-password message clears when the new one changes.
      onChanged: (_) => setState(() {
        _error = null;
        if (controller == _new) {
          _refusedNew = null;
          _newError = null;
        }
        if (controller == _current) _refusedCurrent = null;
      }),
      decoration: InputDecoration(
        labelText: label,
        helperText: helperText,
        helperMaxLines: 3,
        filled: true,
        fillColor: AppColors.card(context),
        prefixIcon: const Icon(Icons.lock_outline, size: 18),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Form(key: _formKey, child: AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Always one child, so removing the banner does not shift the fields'
          // positions in the list and recreate them while the user types.
          if (error == null)
            const SizedBox.shrink()
          else
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: testId('${widget.idPrefix}_error', SpGuidanceCard(
                key: Key('${widget.idPrefix}_error'),
                icon: Icons.error_outline,
                title: 'Şifre güncellenemedi',
                message: error,
                tone: SpTone.danger,
                tonedBorder: true,
              )),
            ),
          _field('${widget.idPrefix}_current', _current, widget.currentLabel,
              action: TextInputAction.next, validator: _validateCurrent),
          const SizedBox(height: AppSpacing.md),
          _field('${widget.idPrefix}_new', _new, 'Yeni Şifre (en az $kMinPasswordLength karakter)',
              action: TextInputAction.next, validator: _validateNew,
              helperText: 'Adınız veya e-posta adresinizle aynı, tekrarlanan ya da sıralı bir şifre kullanmayın.'),
          const SizedBox(height: AppSpacing.md),
          _field('${widget.idPrefix}_confirm', _confirm, 'Yeni Şifre Tekrar',
              action: TextInputAction.done, validator: _validateConfirm),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() => _obscure = !_obscure),
              icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off, size: 18),
              label: Text(_obscure ? 'Şifreleri göster' : 'Şifreleri gizle'),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          testId(widget.submitId, ElevatedButton(
            key: Key(widget.submitId),
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryFill,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md + 2),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.control)),
            ),
            child: Text(_submitting ? 'Kaydediliyor...' : widget.submitLabel),
          )),
        ],
      ),
    ));
  }
}
