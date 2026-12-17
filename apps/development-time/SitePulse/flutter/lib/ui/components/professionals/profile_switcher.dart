import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/professional_models.dart';
import 'package:sitepulse_domain/domain/repositories/professional_repository.dart';

import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../../design_system/sp_feedback.dart';

/// The roles and sites this account holds; hidden when there is only one.
class ProfileSwitcher extends StatefulWidget {
  const ProfileSwitcher({
    super.key,
    required this.onSwitch,
    this.load = true,
    this.repository,
  });

  /// Opens the chosen profile; `false` when it could not be opened.
  final Future<bool> Function(AccountProfile profile) onSwitch;

  /// Off in test mode, where there is no server to list the profiles.
  final bool load;
  final ProfessionalRepository? repository;

  @override
  State<ProfileSwitcher> createState() => _ProfileSwitcherState();
}

class _ProfileSwitcherState extends State<ProfileSwitcher> {
  late final ProfessionalRepository _repository =
      widget.repository ?? RepositoryRegistry.professionals();
  List<AccountProfile> _profiles = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.load) _load();
  }

  Future<void> _load() async {
    try {
      final profiles = await _repository.profiles();
      if (mounted) setState(() => _profiles = profiles);
    } catch (_) {
      // The switcher is optional chrome; the signed-in profile keeps working.
    }
  }

  Future<void> _switch(AccountProfile profile) async {
    setState(() => _busy = true);
    final switched = await widget.onSwitch(profile);
    if (!mounted) return;
    if (switched) {
      Navigator.pop(context);
    } else {
      setState(() => _busy = false);
      SpToast.error(context, 'Görev değiştirilemedi. Tekrar deneyin.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_profiles.length < 2) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.lg),
        Text(
          'Görevlerim',
          style: TextStyle(
            color: AppColors.textSecondary(context),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        testId(
          'profile_role_explanation',
          const Text(
            'Görev değiştirmek yetkilerinizi ve erişiminizi değiştirir.',
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final profile in _profiles)
              testId(
                'profile_${profile.role.name}_${profile.siteId}',
                ChoiceChip(
                  label: Text(
                    '${profile.role.displayName} · ${profile.siteName}',
                  ),
                  selected: profile.active,
                  onSelected: _busy || profile.active
                      ? null
                      : (_) => _switch(profile),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
