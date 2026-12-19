import '../../testing/test_id.dart';

import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../dashboard/dashboard_controller.dart';
import 'app_fullscreen_page.dart';
import 'change_password_form.dart';
import 'professionals/professionals_page.dart';
import 'professionals/profile_switcher.dart';
import 'security_center_page.dart';

import 'package:sitepulse_design_system/ui/design_system/brand_marks.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';

class ProfileRoleSheet extends StatefulWidget {
  final DashboardController controller;

  const ProfileRoleSheet({
    super.key,
    required this.controller,
  });

  @override
  State<ProfileRoleSheet> createState() => _ProfileRoleSheetState();
}

class _ProfileRoleSheetState extends State<ProfileRoleSheet> {
  late final TextEditingController _emailController;
  late final TextEditingController _passwordController;
  bool _showLoginForm = false;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(
      text: widget.controller.userSession.email,
    );
    _passwordController = TextEditingController();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.controller.userSession;

    return AppFullscreenPage(
      title: 'Profil & Rol Yönetimi',
      subtitle: '${session.fullName} • ${session.role.displayName}',
      leading: IconButton(
        icon: Icon(
          Icons.arrow_back_ios_new_rounded,
          color: AppColors.textPrimary(context),
          size: 20,
        ),
        tooltip: AppStrings.back,
        onPressed: () => Navigator.pop(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Profile Header
          Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: AppColors.primaryFill,
                child: Text(
                  (session.fullName.trim().isEmpty
                      ? '?'
                      : session.fullName.trim().substring(0, 1).toUpperCase()),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // A Wrap, so a long role badge moves below the name
                    // instead of squeezing it out of sight on phones.
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          session.fullName,
                          style: TextStyle(
                            color: AppColors.textPrimary(context),
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.accentCyan.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            session.role.displayName,
                            style: TextStyle(
                              color: AppColors.primaryText(context),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${session.email} • ${session.unitName}',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          ProfileSwitcher(
            load: !widget.controller.isTestMode,
            onSwitch: (profile) =>
                widget.controller.switchProfile(profile.siteId, profile.role),
          ),

          if (session.role == UserRole.siteManager) ...[
            const SizedBox(height: AppSpacing.md),
            testId(
              'btn_open_professionals',
              OutlinedButton.icon(
                key: const Key('btn_open_professionals'),
                onPressed: () => AppFullscreenPage.push<void>(
                  context: context,
                  builder: (_) => const ProfessionalsPage(),
                ),
                icon: const Icon(Icons.badge_outlined),
                label: const Text('Muhasebeci ve denetçi'),
              ),
            ),
          ],

          if (widget.controller.isTestMode) ...[
            const SizedBox(height: 20),
            Divider(color: AppColors.border(context)),
            const SizedBox(height: 12),
            // Role Switcher Chips
            Text(
              'Rol Önizleme (Hızlı Değiştir)',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: UserRole.values.map((role) {
                final isSelected = session.role == role;
                return ChoiceChip(
                  label: Text(role.displayName),
                  selected: isSelected,
                  onSelected: (_) {
                    widget.controller.switchSessionRole(role);
                    Navigator.pop(context);
                  },
                  selectedColor: AppColors.primaryFill,
                  backgroundColor: AppColors.card(context),
                  labelStyle: TextStyle(
                    color: isSelected
                        ? Colors.white
                        : AppColors.textPrimary(context),
                    fontSize: 12,
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                );
              }).toList(),
            ),
          ],

          const SizedBox(height: 18),
          Divider(color: AppColors.border(context)),
          const SizedBox(height: 12),

          // Multi-Auth Section
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runAlignment: WrapAlignment.spaceBetween,
            runSpacing: AppSpacing.xs,
            children: [
              Text(
                AppStrings.signInOptions,
                style: TextStyle(
                  color: AppColors.textSecondary(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextButton(
                onPressed: () {
                  setState(() {
                    _showLoginForm = !_showLoginForm;
                  });
                },
                child: Text(
                  _showLoginForm ? 'Gizle' : 'Şifre ile Giriş Yap',
                  style: TextStyle(
                    color: AppColors.primaryText(context),
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Google SSO Button
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                widget.controller.loginWithGoogle();
                Navigator.pop(context);
              },
              icon: const GoogleMark(size: 20),
              label: Text(
                'Google Hesabı ile Giriş Yap',
                style: TextStyle(
                  color: AppColors.textPrimary(context),
                  fontSize: 13,
                ),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: AppColors.border(context)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),

          if (_showLoginForm) ...[
            const SizedBox(height: 12),
            TextFormField(
              textInputAction: TextInputAction.next,
              controller: _emailController,
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 13,
              ),
              decoration: InputDecoration(
                labelText: 'E-posta',
                labelStyle: TextStyle(color: AppColors.textSecondary(context)),
                filled: true,
                fillColor: AppColors.background(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submitPasswordLogin(),
              controller: _passwordController,
              obscureText: true,
              style: TextStyle(
                color: AppColors.textPrimary(context),
                fontSize: 13,
              ),
              decoration: InputDecoration(
                labelText: 'Şifre',
                labelStyle: TextStyle(color: AppColors.textSecondary(context)),
                filled: true,
                fillColor: AppColors.background(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _submitPasswordLogin,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Şifreyle Giriş Yap',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],

          const SizedBox(height: 20),
          Divider(color: AppColors.border(context)),
          const SizedBox(height: 12),

          // Tenant Isolation & Permission Scopes
          Text(
            'Aktif Yetki & İzolasyon Kapsamı',
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          ...session.permissions.map((perm) {
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.background(context),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: perm.isGranted
                      ? AppColors.accentGreen.withValues(alpha: 0.3)
                      : AppColors.border(context),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    perm.isGranted ? Icons.check_circle : Icons.block,
                    color: perm.isGranted
                        ? AppColors.accentGreen
                        : AppColors.accentRed,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          perm.title,
                          style: TextStyle(
                            color: perm.isGranted
                                ? AppColors.textPrimary(context)
                                : AppColors.textSecondary(context),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          perm.isolationNote,
                          style: TextStyle(
                            color: AppColors.textSecondary(context),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: testId(
              'btn_change_password_sheet',
              OutlinedButton.icon(
                key: const Key('btn_change_password_sheet'),
                onPressed: () => _showChangePasswordDialog(context),
                icon: const Icon(
                  Icons.password,
                  color: AppColors.accentCyan,
                  size: 18,
                ),
                label: Text(
                  'Şifre Değiştir',
                  style: TextStyle(
                    color: AppColors.primaryText(context),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: AppColors.accentCyan.withValues(alpha: 0.4),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          if (widget.controller.userSession.hasPermission('AUDIT_LOG_READ'))
            SizedBox(
              width: double.infinity,
              child: testId(
                'btn_security_center',
                OutlinedButton.icon(
                  key: const Key('btn_security_center'),
                  onPressed: () => AppFullscreenPage.push<void>(
                    context: context,
                    builder: (_) => SecurityCenterPage(
                      session: widget.controller.userSession,
                    ),
                  ),
                  icon: const Icon(
                    Icons.security_outlined,
                    color: AppColors.accentCyan,
                    size: 18,
                  ),
                  label: Text(
                    'Denetim kayıtları',
                    style: TextStyle(
                      color: AppColors.primaryText(context),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: AppColors.accentCyan.withValues(alpha: 0.4),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          _sectionTitle(context, 'Görünüm'),
          const SizedBox(height: AppSpacing.sm),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: widget.controller.themeNotifier,
            builder: (context, mode, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                testId(
                  'btn_profile_toggle_theme',
                  SwitchListTile(
                    key: const Key('btn_profile_toggle_theme'),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      side: BorderSide(color: AppColors.border(context)),
                    ),
                    secondary: Icon(
                      widget.controller.isDarkMode
                          ? Icons.dark_mode_rounded
                          : Icons.light_mode_rounded,
                      color: AppColors.textSecondary(context),
                    ),
                    title: Text(
                      'Koyu tema',
                      style: TextStyle(
                        color: AppColors.textPrimary(context),
                        fontSize: 14,
                      ),
                    ),
                    subtitle: Text(
                      mode == ThemeMode.system
                          ? 'Sistem ayarını izliyor'
                          : 'Seçiminiz bu cihazda saklanır',
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                    value: widget.controller.isDarkMode,
                    onChanged: (_) => widget.controller.toggleTheme(),
                  ),
                  label: widget.controller.isDarkMode ? 'theme:dark' : 'theme:light',
                ),
                if (mode != ThemeMode.system)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: testId(
                      'btn_profile_theme_follow_system',
                      TextButton(
                        key: const Key('btn_profile_theme_follow_system'),
                        onPressed: () =>
                            widget.controller.setThemeMode(ThemeMode.system),
                        child: const Text('Sistem temasını kullan'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (kShowDevTools) ...[
            const SizedBox(height: AppSpacing.lg),
            _sectionTitle(context, 'Geliştirici araçları'),
            const SizedBox(height: AppSpacing.sm),
            testId(
              'btn_dev_simulate_offline',
              SwitchListTile(
                key: const Key('btn_dev_simulate_offline'),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  side: BorderSide(color: AppColors.border(context)),
                ),
                secondary: Icon(
                  Icons.cloud_off_rounded,
                  color: AppColors.textSecondary(context),
                ),
                title: Text(
                  'Çevrimdışı modu simüle et',
                  style: TextStyle(
                    color: AppColors.textPrimary(context),
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  'Yalnızca geliştirme ve test derlemelerinde görünür',
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                  ),
                ),
                value: widget.controller.isOffline,
                onChanged: (v) =>
                    setState(() => widget.controller.toggleOfflineMode(v)),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
          SizedBox(
            width: double.infinity,
            child: testId(
              'btn_logout',
              OutlinedButton.icon(
                key: const Key('btn_logout'),
                onPressed: () => _confirmLogout(context),
                icon: Icon(
                  Icons.logout_rounded,
                  color: AppColors.dangerText(context),
                  size: 20,
                ),
                label: Text(
                  'Çıkış Yap',
                  style: TextStyle(
                    color: AppColors.dangerText(context),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppColors.accentRed.withValues(alpha: 0.4)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) => Semantics(
    header: true,
    child: Text(
      text,
      style: TextStyle(
        color: AppColors.textSecondary(context),
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  void _submitPasswordLogin() {
    widget.controller.loginWithPassword(_emailController.text, _passwordController.text);
    Navigator.pop(context);
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final navigator = Navigator.of(context);
    final confirmed = await showSpConfirmDialog(
      context,
      title: 'Çıkış yapılsın mı?',
      message:
          '${widget.controller.userSession.fullName} oturumu kapatılacak ve giriş ekranına döneceksiniz.',
      confirmLabel: 'Çıkış Yap',
      destructive: true,
      confirmKey: 'btn_confirm_logout',
    );
    if (!confirmed || !mounted) return;
    navigator.pop();
    widget.controller.logout();
  }

  void _showChangePasswordDialog(BuildContext context) {
    AppFullscreenPage.push<Object?>(
      context: context,
      builder: (ctx) => AppFullscreenPage(
        title: 'Şifre Değiştir',
        subtitle:
            '${widget.controller.userSession.fullName} (${widget.controller.userSession.email})',
        icon: const Icon(Icons.password, color: AppColors.accentCyan, size: 20),
        child: ChangePasswordForm(
          controller: widget.controller,
          idPrefix: 'profile_change_password',
          submitId: 'btn_submit_profile_change_password',
          onChanged: () {
            Navigator.pop(ctx);
            SpToast.success(context, 'Şifreniz başarıyla güncellendi.');
          },
        ),
      ),
    );
  }
}
