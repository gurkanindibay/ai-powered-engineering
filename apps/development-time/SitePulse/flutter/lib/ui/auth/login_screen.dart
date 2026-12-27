import 'dart:async';

import 'package:sitepulse/repository_registry.dart';

import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';

import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';

import '../../l10n/app_strings.dart';
import '../../testing/test_id.dart';
import '../dashboard/dashboard_controller.dart';

import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import 'dev_quick_login.dart';
import 'google_sign_in_entry.dart';

String? _validateLoginPassword(String? value) =>
    (value ?? '').isEmpty ? 'Şifre alanı boş bırakılamaz.' : null;

/// The single sign-in form. The user never picks a role: the backend returns it
/// with the session and the router opens the matching dashboard.
class LoginScreen extends StatefulWidget {
  final DashboardController controller;

  const LoginScreen({super.key, required this.controller});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _emailController;
  late final TextEditingController _passwordController;

  bool _obscurePassword = true;
  bool _isSubmitting = false;
  String? _localError;

  @override
  void initState() {
    super.initState();
    // In E2E builds the fake Google provider returns to /#/login with a token;
    // consume it once so the controller can finish the sign-in.
    unawaited(widget.controller.consumeFakeGoogleRedirect());

    final isTest = widget.controller.isTestMode;
    _emailController = TextEditingController(
      text: isTest ? 'yonetici@begonya.com' : '',
    );
    _passwordController = TextEditingController(
      text: isTest ? 'Password123' : '',
    );
    widget.controller.addListener(_onControllerUpdate);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerUpdate);
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _onControllerUpdate() {
    if (mounted) setState(() {});
  }

  void _prefill(String email, String? password) {
    setState(() {
      _emailController.text = email;
      if (password != null) _passwordController.text = password;
      _localError = null;
    });
  }

  int _formGeneration = 0;

  void _clearError() {
    if (_localError != null || widget.controller.authMessage != null) {
      setState(() => _localError = null);
      widget.controller.clearAuthMessage();
    }
  }

  void _clearCacheAndForm() {
    setState(() => _localError = null);
    widget.controller.clearAuthMessage();
    widget.controller.clearAllLoginCache();
    _emailController.clear();
    _passwordController.clear();
    // New field states: a cleared field that was already typed in would
    // otherwise report itself as missing at once.
    setState(() => _formGeneration++);
    SpToast.info(context, 'Giriş önbelleği ve form alanları temizlendi.');
  }

  Future<void> _submit() async {
    // Enter and the button can both fire before the disabled state is built.
    if (_isSubmitting) return;
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      const msg = 'Lütfen e-posta ve şifrenizi eksiksiz giriniz.';
      setState(() => _localError = msg);
      SpToast.warning(context, msg);
      return;
    }

    // Nothing from an earlier attempt may follow the user past sign-in.
    ScaffoldMessenger.of(context).clearSnackBars();
    setState(() {
      _isSubmitting = true;
      _localError = null;
    });

    try {
      final success = await widget.controller.loginWithPassword(
        email,
        password,
        // A manager starts in the cockpit and switches to their own flat from
        // the dashboard; other roles ignore the manager path.
        adminPath: SiteAdminActivePath.managerCockpit,
      );

      if (!mounted || success) return;

      final errorMsg =
          widget.controller.authMessage ??
          'Giriş başarısız: E-posta veya şifre hatalı.';
      setState(() => _localError = errorMsg);
    } catch (e) {
      if (mounted) {
        final errorMsg = AppStrings.userErrorMessage(e);
        setState(() => _localError = errorMsg);
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _requestRecovery() async {
    final email = _emailController.text.trim();
    if (validatePersonEmail(email) != null) {
      SpToast.warning(context, 'Lütfen geçerli bir e-posta adresi girin.');
      return;
    }
    setState(() => _isSubmitting = true);
    try {
      await RepositoryRegistry.authSecurity().requestPasswordReset(
        email: email,
      );
      if (mounted)
        SpToast.info(
          context,
          'Bu adresle kayıtlı uygun bir hesap varsa şifre bağlantısı gönderilecektir.',
        );
    } catch (_) {
      if (mounted)
        SpToast.error(context, 'İstek gönderilemedi. Lütfen tekrar deneyin.');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.isDark(context)
          ? AppColors.darkBackground
          : AppColors.lightBackground,
      appBar: _buildAppBar(context),
      body: AutofillGroup(
        // One group so password managers fill and save the login form.
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildWelcome(context),
                    const SizedBox(height: 16),
                    if (widget.controller.authSessionStore.sessionNotice
                        case final notice?) ...[
                      testId(
                        'login_session_notice',
                        SpGuidanceCard(
                          key: const Key('login_session_notice'),
                          icon: Icons.lock_clock_outlined,
                          title: AppStrings.sessionEndedTitle,
                          message: notice,
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    _buildSignInForm(context),
                    if (DevQuickLoginPanel.isAvailable(widget.controller)) ...[
                      const SizedBox(height: 16),
                      DevQuickLoginPanel(
                        controller: widget.controller,
                        onPrefill: _prefill,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final isDark = AppColors.isDark(context);
    return AppBar(
      title: Row(
        children: [
          const Icon(Icons.flash_on, color: AppColors.accentCyan, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'SitePulse',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 18,
                letterSpacing: -0.5,
                color: AppColors.textPrimary(context),
              ),
            ),
          ),
        ],
      ),
      actions: [
        testId(
          'btn_toggle_theme',
          IconButton(
            tooltip: 'Tema Değiştir',
            icon: Icon(
              isDark ? Icons.light_mode : Icons.dark_mode,
              color: AppColors.textSecondary(context),
              size: 20,
            ),
            onPressed: () => widget.controller.toggleTheme(),
          ),
          label: isDark ? 'theme:dark' : 'theme:light',
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _buildWelcome(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Hoş Geldiniz!',
          style: TextStyle(
            color: AppColors.textPrimary(context),
            fontSize: 22,
            fontWeight: FontWeight.bold,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'E-posta adresiniz ve şifrenizle giriş yapın. Hesabınızın rolüne uygun ekran otomatik açılır.',
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 13,
            height: 1.4,
          ),
        ),
      ],
    );
  }

  InputDecoration _fieldDecoration(
    BuildContext context, {
    required String label,
    required IconData icon,
    String? hint,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(
        color: AppColors.textSecondary(context),
        fontSize: 12,
      ),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      prefixIcon: Icon(icon, size: 18),
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    );
  }

  Widget _buildSignInForm(BuildContext context) {
    final fieldStyle = TextStyle(
      color: AppColors.textPrimary(context),
      fontSize: 13,
    );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildErrorBanner(context),
          testId(
            'login_email',
            TextFormField(
              key: ValueKey('login_email_field_$_formGeneration'),
              controller: _emailController,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: validatePersonEmail,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [
                AutofillHints.email,
                AutofillHints.username,
              ],
              textInputAction: TextInputAction.next,
              onChanged: (_) => _clearError(),
              style: fieldStyle,
              decoration: _fieldDecoration(
                context,
                label: 'E-posta Adresi',
                hint: 'ornek@email.com',
                icon: Icons.email_outlined,
              ),
            ),
          ),
          const SizedBox(height: 12),
          testId(
            'login_password',
            TextFormField(
              key: ValueKey('login_password_field_$_formGeneration'),
              controller: _passwordController,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: _validateLoginPassword,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) {
                if (!_isSubmitting) _submit();
              },
              obscureText: _obscurePassword,
              onChanged: (_) => _clearError(),
              style: fieldStyle,
              decoration: _fieldDecoration(
                context,
                label: 'Şifre',
                icon: Icons.lock_outline,
                suffixIcon: IconButton(
                  tooltip: _obscurePassword
                      ? 'Şifreyi göster'
                      : 'Şifreyi gizle',
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_off : Icons.visibility,
                    size: 18,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          testId(
            'login_submit',
            ElevatedButton.icon(
              onPressed: _isSubmitting ? null : _submit,
              icon: _isSubmitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.login, size: 18),
              label: Text(
                _isSubmitting ? 'Giriş Yapılıyor...' : 'Giriş Yap',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryFill,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: _isSubmitting ? null : _requestRecovery,
            child: const Text('Şifremi unuttum'),
          ),
          const SizedBox(height: 10),
          testId(
            'btn_google_sign_in',
            Center(child: buildGoogleSignInEntry(widget.controller)),
          ),
          const SizedBox(height: 4),
          Center(
            child: testId(
              'btn_clear_login_cache',
              TextButton.icon(
                key: const Key('btn_clear_login_cache'),
                onPressed: _clearCacheAndForm,
                icon: const Icon(Icons.cleaning_services_outlined, size: 13),
                label: const Text(
                  'Formu Temizle',
                  style: TextStyle(fontSize: 12),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textSecondary(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(BuildContext context) {
    final message =
        _localError ??
        (!widget.controller.isAuthenticated
            ? widget.controller.authMessage
            : null);
    if (message == null || message.trim().isEmpty)
      return const SizedBox.shrink();

    return testId(
      'login_error_banner',
      Container(
        key: const Key('login_error_banner'),
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.accentRed.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppColors.accentRed.withValues(alpha: 0.6),
            width: 1.5,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.error_outline,
              color: AppColors.accentRed,
              size: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Giriş Yapılamadı',
                    style: TextStyle(
                      color: AppColors.dangerText(context),
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    message,
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 12,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: AppStrings.close,
              icon: const Icon(
                SpIcons.close,
                size: 16,
                color: AppColors.accentRed,
              ),
              onPressed: () {
                setState(() {
                  _localError = null;
                });
                widget.controller.clearAuthMessage();
              },
              constraints: const BoxConstraints(),
              padding: EdgeInsets.zero,
            ),
          ],
        ),
      ),
    );
  }
}
