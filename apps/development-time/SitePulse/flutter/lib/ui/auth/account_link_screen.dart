import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse/repository_registry.dart';

import '../../testing/test_id.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../../l10n/app_strings.dart';

/// What a single-use account link does.
enum AccountLinkKind {
  /// `#/activate?token=…`: the person sets the first password of an account a manager created.
  activate,

  resetPassword,

  /// `#/confirm-email?token=…`: the new address confirms a login email change.
  confirmEmail,
}

/// The page a person reaches from the link in their email (person module S2, S3, S5).
///
/// A site manager never sees or chooses a resident's password; this page is the
/// only place it is set. Every outcome is stated plainly, and an unusable link
/// says what to do next.
class AccountLinkScreen extends StatefulWidget {
  final AccountLinkKind kind;
  final String token;

  /// Returns to the sign-in page.
  final VoidCallback onDone;
  final AuthSecurityRepository? repository;

  const AccountLinkScreen({
    super.key,
    required this.kind,
    required this.token,
    required this.onDone,
    this.repository,
  });

  @override
  State<AccountLinkScreen> createState() => _AccountLinkScreenState();
}

enum _Stage { form, working, done, failed }

class _AccountLinkScreenState extends State<AccountLinkScreen> {
  /// Matches the server's `MIN_PASSWORD_LENGTH`.
  static const minPasswordLength = 10;

  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _obscure = true;
  _Stage _stage = _Stage.form;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.token.trim().isEmpty) {
      _stage = _Stage.failed;
      _error = 'Bağlantı eksik. E-postadaki bağlantıyı tamamen açın.';
    } else if (widget.kind == AccountLinkKind.confirmEmail) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _submit());
    }
  }

  @override
  void dispose() {
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (widget.kind != AccountLinkKind.confirmEmail &&
        !(_formKey.currentState?.validate() ?? false))
      return;
    setState(() {
      _stage = _Stage.working;
      _error = null;
    });
    final repo = widget.repository ?? RepositoryRegistry.authSecurity();
    try {
      if (widget.kind == AccountLinkKind.activate) {
        await repo.activateAccount(
          token: widget.token,
          newPassword: _password.text,
        );
      } else if (widget.kind == AccountLinkKind.resetPassword) {
        await repo.resetPassword(
          token: widget.token,
          newPassword: _password.text,
        );
      } else {
        await repo.confirmEmail(token: widget.token);
      }
      if (mounted) setState(() => _stage = _Stage.done);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        // The form stays usable for a password-policy refusal; any token problem ends the flow.
        final tokenProblem = e.message.contains('invalid or has expired');
        _stage = tokenProblem || widget.kind == AccountLinkKind.confirmEmail
            ? _Stage.failed
            : _Stage.form;
        _error = tokenProblem
            ? switch (widget.kind) {
                AccountLinkKind.resetPassword => 'Bu bağlantı geçersiz veya süresi dolmuş. Giriş ekranından yeni bir şifre sıfırlama bağlantısı isteyin.',
                AccountLinkKind.activate => 'Bu bağlantı geçersiz veya süresi dolmuş. Site yöneticinizden yeni bir etkinleştirme bağlantısı isteyin.',
                AccountLinkKind.confirmEmail => 'Bu bağlantı geçersiz veya süresi dolmuş. E-posta değişikliği için site yöneticinizden yeni bir bağlantı isteyin.',
              }
            : AppStrings.userErrorMessage(e);
      });
    } catch (e) {
      AppLogger.warn(
        'Account link request did not reach the server',
        tag: 'AccountLink',
        error: e,
      );
      if (!mounted) return;
      setState(() {
        _stage = widget.kind == AccountLinkKind.confirmEmail
            ? _Stage.failed
            : _Stage.form;
        _error =
            'Sunucuya ulaşılamadı. Bağlantınızı kontrol edip tekrar deneyin.';
      });
    }
  }

  String? _validatePassword(String? value) {
    final text = value ?? '';
    if (text.length < minPasswordLength)
      return 'Şifre en az $minPasswordLength karakter olmalı.';
    return null;
  }

  String? _validateRepeat(String? value) =>
      value == _password.text ? null : 'Şifreler aynı değil.';

  @override
  Widget build(BuildContext context) {
    final activate = widget.kind != AccountLinkKind.confirmEmail;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.kind == AccountLinkKind.resetPassword
              ? 'Şifre sıfırlama'
              : activate
              ? 'Hesabınızı etkinleştirin'
              : 'E-posta değişikliği',
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.xl),
              children: [..._content(context, activate)],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, bool activate) {
    switch (_stage) {
      case _Stage.done:
        return [
          testId(
            'account_link_done',
            SpGuidanceCard(
              icon: Icons.verified_outlined,
              title: activate
                  ? 'Hesabınız hazır'
                  : 'E-posta adresiniz güncellendi',
              message: activate
                  ? 'Şifreniz kaydedildi. E-posta adresiniz ve yeni şifrenizle giriş yapabilirsiniz.'
                  : 'Bundan sonra yeni e-posta adresinizle giriş yapın. Açık oturumlarınız kapatıldı.',
              tone: SpTone.success,
              prominent: true,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          testId(
            'account_link_to_login',
            FilledButton(
              onPressed: widget.onDone,
              child: const Text('Giriş ekranına git'),
            ),
          ),
        ];
      case _Stage.failed:
        return [
          testId(
            'account_link_failed',
            SpGuidanceCard(
              icon: Icons.link_off,
              title: 'Bağlantı kullanılamıyor',
              message: _error ?? 'Bu bağlantı kullanılamıyor.',
              tone: SpTone.warning,
              prominent: true,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton(
            onPressed: widget.onDone,
            child: const Text('Giriş ekranına git'),
          ),
        ];
      case _Stage.working:
        if (!activate) {
          return const [
            Center(
              child: Padding(
                padding: EdgeInsets.all(AppSpacing.xl),
                child: CircularProgressIndicator(),
              ),
            ),
            Text(
              'E-posta değişikliği onaylanıyor…',
              textAlign: TextAlign.center,
            ),
          ];
        }
        return _form(context, busy: true);
      case _Stage.form:
        return _form(context, busy: false);
    }
  }

  List<Widget> _form(BuildContext context, {required bool busy}) {
    return [
      SpGuidanceCard(
        icon: Icons.lock_outline,
        title: 'Şifrenizi belirleyin',
        message: widget.kind == AccountLinkKind.resetPassword
            ? 'Yeni şifrenizi belirleyin. Bağlantı bir kez kullanılabilir.'
            : 'Site yöneticiniz sizin için bir hesap oluşturdu. Şifreyi yalnızca siz belirlersiniz; bağlantı bir kez kullanılabilir.',
      ),
      const SizedBox(height: AppSpacing.xl),
      Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            testId(
              'account_link_password',
              TextFormField(
                textInputAction: TextInputAction.next,
                key: const Key('account_link_password'),
                controller: _password,
                obscureText: _obscure,
                autofillHints: const [AutofillHints.newPassword],
                enabled: !busy,
                validator: _validatePassword,
                decoration: InputDecoration(
                  labelText: 'Yeni şifre',
                  helperText: 'En az $minPasswordLength karakter',
                  suffixIcon: IconButton(
                    tooltip: _obscure ? 'Şifreyi göster' : 'Şifreyi gizle',
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            testId(
              'account_link_password_repeat',
              TextFormField(
                textInputAction: TextInputAction.done,
                key: const Key('account_link_password_repeat'),
                controller: _repeat,
                obscureText: _obscure,
                autofillHints: const [AutofillHints.newPassword],
                enabled: !busy,
                validator: _validateRepeat,
                decoration: const InputDecoration(
                  labelText: 'Yeni şifre (tekrar)',
                ),
                onFieldSubmitted: (_) => busy ? null : _submit(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                _error!,
                style: TextStyle(color: SpTone.danger.foreground(context)),
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            testId(
              'account_link_submit',
              FilledButton(
                key: const Key('account_link_submit'),
                onPressed: busy ? null : _submit,
                child: busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Şifremi kaydet'),
              ),
            ),
          ],
        ),
      ),
    ];
  }
}
