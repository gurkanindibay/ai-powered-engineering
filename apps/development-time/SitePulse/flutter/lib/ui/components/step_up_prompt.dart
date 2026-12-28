import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse/repository_registry.dart';
import '../../testing/test_id.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'app_fullscreen_page.dart';

/// Asks the signed-in user to re-enter their password before a sensitive action
/// (the server answers `STEP_UP_REQUIRED`). Returns `true` once the server has
/// verified it; the verification then covers sensitive actions for a few minutes.
///
/// Shared: use it for any action guarded by step-up (login email change,
/// ownership transfer, payment reversal) instead of a screen-local password form.
Future<bool> showStepUpPrompt(
  BuildContext context, {
  required String reason,
  AuthSecurityRepository? repository,
}) async {
  // An error from an earlier attempt must not cover the password prompt.
  ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
  final verified = await AppFullscreenPage.push<bool>(
    context: context,
    builder: (_) => StepUpPromptPage(reason: reason, repository: repository),
  );
  return verified ?? false;
}

const stepUpEmptyPasswordMessage = 'Şifrenizi girin.';
const stepUpWrongPasswordMessage = 'Şifre yanlış. Kontrol edip tekrar deneyin.';

/// Why a step-up verification request failed, independent of display language.
enum StepUpFailure { sessionExpired, tooManyAttempts, unreachable }

/// Classifies a step-up verification error so that a rate limit, an expired
/// session or an unreachable server is never reported as a wrong password.
/// Each page renders the result in its own language.
StepUpFailure classifyStepUpFailure(Object error) {
  if (error is ApiException) {
    if (error.statusCode == 401) return StepUpFailure.sessionExpired;
    if (error.statusCode == 429) return StepUpFailure.tooManyAttempts;
  }
  return StepUpFailure.unreachable;
}

/// Turkish message for [classifyStepUpFailure] (used by [StepUpPromptPage]).
String stepUpFailureMessage(Object error) =>
    switch (classifyStepUpFailure(error)) {
      StepUpFailure.sessionExpired =>
        'Oturumunuzun süresi doldu. Lütfen yeniden giriş yapın.',
      StepUpFailure.tooManyAttempts =>
        'Çok fazla deneme yaptınız. Bir dakika bekleyip tekrar deneyin.',
      StepUpFailure.unreachable =>
        'Sunucuya ulaşılamadı. Biraz sonra tekrar deneyin.',
    };

/// Runs [action]; when its result reports `needs_step_up`, asks for the password
/// with [showStepUpPrompt] and runs [action] once more. Use it for controller calls
/// that return a result map instead of throwing `STEP_UP_REQUIRED`.
Future<Map<String, dynamic>?> runWithStepUp(
  BuildContext context, {
  required String reason,
  required Future<Map<String, dynamic>?> Function() action,
  AuthSecurityRepository? repository,
}) async {
  final first = await action();
  if (first?['needs_step_up'] != true || !context.mounted) return first;
  final verified = await showStepUpPrompt(context, reason: reason, repository: repository);
  return verified ? action() : first;
}

class StepUpPromptPage extends StatefulWidget {
  final String reason;
  final AuthSecurityRepository? repository;

  const StepUpPromptPage({super.key, required this.reason, this.repository});

  @override
  State<StepUpPromptPage> createState() => _StepUpPromptPageState();
}

class _StepUpPromptPageState extends State<StepUpPromptPage> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  AuthSecurityRepository get _repo =>
      widget.repository ?? RepositoryRegistry.authSecurity();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_password.text.isEmpty) {
      setState(() => _error = stepUpEmptyPasswordMessage);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final password = _password.text;
    _password.clear();
    try {
      final verified = await _repo.verifyStepUpPassword(password);
      if (!mounted) return;
      if (verified) {
        Navigator.pop(context, true);
        return;
      }
      setState(() => _error = stepUpWrongPasswordMessage);
    } catch (error) {
      if (mounted) setState(() => _error = stepUpFailureMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppFullscreenPage(
      title: 'Şifrenizi doğrulayın',
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          testId('btn_step_up_verify', FilledButton(
            key: const Key('btn_step_up_verify'),
            onPressed: _busy ? null : _verify,
            child: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Doğrula ve devam et'),
          )),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpGuidanceCard(
            icon: Icons.verified_user_outlined,
            title: 'Güvenli işlem',
            message: widget.reason,
          ),
          const SizedBox(height: AppSpacing.xl),
          testId('step_up_password', TextFormField(
            textInputAction: TextInputAction.done,
            key: const Key('step_up_password'),
            controller: _password,
            obscureText: true,
            autofocus: true,
            enableSuggestions: false,
            autocorrect: false,
            autofillHints: const [AutofillHints.password],
            enabled: !_busy,
            onFieldSubmitted: (_) => _busy ? null : _verify(),
            decoration: const InputDecoration(labelText: 'Şifreniz'),
          )),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(_error!, style: TextStyle(color: SpTone.danger.foreground(context))),
          ],
        ],
      ),
    );
  }
}
