import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/testing/test_id.dart';
import 'package:sitepulse/ui/design_system/sp_clipboard.dart';
import 'package:sitepulse/ui/design_system/sp_filter_chip.dart';
import 'package:sitepulse/ui/residents/household_relationship_items.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tonal_button.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/household_relationship.dart';
import 'package:sitepulse_domain/domain/models/public_registration_models.dart';
import 'package:sitepulse_domain/domain/repositories/public_registration_repository.dart';
import 'package:sitepulse_domain/domain/validation/person_validators.dart';

import '../view_models/public_registration_controller.dart';

/// Public unauthenticated self-registration screen for site and unit invite links.
class PublicRegistrationScreen extends StatefulWidget {
  final PublicRegistrationRouteTarget target;
  final VoidCallback onDone;
  final PublicRegistrationRepository? repository;

  const PublicRegistrationScreen({
    super.key,
    required this.target,
    required this.onDone,
    this.repository,
  });

  @override
  State<PublicRegistrationScreen> createState() =>
      _PublicRegistrationScreenState();
}

class _PublicRegistrationScreenState extends State<PublicRegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  late PublicRegistrationViewModel _viewModel;
  late final TextEditingController _tokenController;
  final _blockController = TextEditingController();
  final _unitNoController = TextEditingController();
  final _floorController = TextEditingController();
  final _fullNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tokenController = TextEditingController(text: widget.target.token);
    _viewModel = PublicRegistrationViewModel(
      target: widget.target,
      repository: widget.repository ?? RepositoryRegistry.publicRegistration(),
    );
  }

  @override
  void didUpdateWidget(covariant PublicRegistrationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target != widget.target ||
        oldWidget.repository != widget.repository) {
      _viewModel.dispose();
      _tokenController.text = widget.target.token;
      _viewModel = PublicRegistrationViewModel(
        target: widget.target,
        repository:
            widget.repository ?? RepositoryRegistry.publicRegistration(),
      );
    }
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _tokenController.dispose();
    _blockController.dispose();
    _unitNoController.dispose();
    _floorController.dispose();
    _fullNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (widget.target.isUnitInvite) {
      await _viewModel.submitUnitRegistration(
        token: _tokenController.text,
        fullName: _fullNameController.text,
        email: _emailController.text,
        phone: _phoneController.text,
      );
      return;
    }
    final unitNo = int.parse(_unitNoController.text.trim());
    final floorText = _floorController.text.trim();
    final floor = floorText.isEmpty ? 0 : int.parse(floorText);
    await _viewModel.submitSiteRegistration(
      token: _tokenController.text,
      block: _blockController.text,
      unitNo: unitNo,
      floor: floor,
      fullName: _fullNameController.text,
      email: _emailController.text,
      phone: _phoneController.text,
    );
  }

  String? _validateRequired(String? value, String message) =>
      (value ?? '').trim().isEmpty ? message : null;

  String? _validateUnitNo(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Daire numarası gerekli.';
    final parsed = int.tryParse(v);
    if (parsed == null || parsed <= 0) {
      return 'Geçerli bir daire numarası girin.';
    }
    return null;
  }

  String? _invitationTip() {
    final preview = _viewModel.preview;
    if (preview == null) return null;
    final unit = preview.unitLabel;
    return unit == null
        ? 'Site: ${preview.siteName}'
        : 'Site: ${preview.siteName} • Daire: $unit';
  }

  String? _validateFloor(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return null;
    if (int.tryParse(v) == null) return 'Geçerli bir kat numarası girin.';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isUnit = widget.target.isUnitInvite;
    return Scaffold(
      appBar: AppBar(
        title: Text(isUnit ? 'Daireye Sakin Kaydı' : 'Siteye Sakin Kaydı'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListenableBuilder(
                listenable: _viewModel,
                builder: (context, _) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: switch (_viewModel.stage) {
                      PublicRegistrationStage.invalidToken =>
                        _buildInvalidToken(context),
                      PublicRegistrationStage.submittedPending =>
                        _buildPendingSuccess(context),
                      PublicRegistrationStage.completedUnitResident =>
                        _buildUnitSuccess(context),
                      PublicRegistrationStage.form => _buildForm(context),
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildInvalidToken(BuildContext context) {
    return [
      testId(
        'public_registration_invalid_token',
        SpGuidanceCard(
          key: const Key('public_registration_invalid_token'),
          icon: Icons.link_off,
          title: 'Davet Bağlantısı Geçersiz veya Süresi Dolmuş',
          message: _viewModel.errorMessage ?? 'Bu davet bağlantısı kullanılamıyor. Lütfen yeni bir davet bağlantısı isteyin.',
          tone: SpTone.warning,
          prominent: true,
          tonedBorder: true,
        ),
      ),
      if (_viewModel.canRetryWithAnotherToken) ...[
        const SizedBox(height: AppSpacing.lg),
        testId(
          'public_registration_retry_button',
          FilledButton(
            key: const Key('public_registration_retry_button'),
            onPressed: _viewModel.retryWithAnotherToken,
            child: const Text('Farklı Davet Kodu Dene'),
          ),
        ),
      ],
      const SizedBox(height: AppSpacing.md),
      testId(
        'public_registration_to_login',
        OutlinedButton(
          key: const Key('public_registration_to_login'),
          onPressed: widget.onDone,
          child: const Text('Giriş Ekranına Dön'),
        ),
      ),
    ];
  }

  List<Widget> _buildPendingSuccess(BuildContext context) {
    final result = _viewModel.pendingResult!;
    final roleLabel = result.isResident ? 'Ev Sakini' : 'Kat Maliki';
    return [
      testId(
        'public_registration_pending_success',
        SpGuidanceCard(
          key: const Key('public_registration_pending_success'),
          icon: Icons.mark_email_read_outlined,
          title: 'Başvurunuz Alındı',
          message:
              '${unitLabel(result.block, result.unitNo)} ($roleLabel) için kayıt başvurunuz site yöneticisi onayına iletildi. '
              'Sonucu size site yöneticiniz iletir: onaylanırsa giriş bilgilerinizi, reddedilirse gerekçesini ondan alırsınız. '
              'Durumu öğrenmek için başvuru numaranızla site yöneticinize ulaşın.',
          tone: SpTone.success,
          prominent: true,
          tonedBorder: true,
          tip: 'Başvuru No: #${result.requestId}',
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      Center(
        child: testId(
          'public_registration_status_badge',
          const SpStatusBadge(
            key: Key('public_registration_status_badge'),
            label: 'Onay Bekliyor',
            tone: SpTone.warning,
            icon: Icons.hourglass_top,
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.xl),
      testId(
        'public_registration_done_button',
        FilledButton(
          key: const Key('public_registration_done_button'),
          onPressed: widget.onDone,
          child: const Text('Giriş Ekranına Git'),
        ),
      ),
    ];
  }

  List<Widget> _buildUnitSuccess(BuildContext context) {
    final result = _viewModel.unitResult!;
    final hasTempPassword = result.temporaryPassword.trim().isNotEmpty;
    return [
      testId(
        'public_registration_unit_success',
        SpGuidanceCard(
          key: const Key('public_registration_unit_success'),
          icon: Icons.verified_outlined,
          title: 'Kaydınız Tamamlandı',
          message:
              '${result.fullName} için daire sakini hesabınız oluşturuldu. İlk girişinizde geçici şifrenizi değiştirmeniz istenecektir.'
              '${hasTempPassword ? ' Bu şifre yalnızca şimdi gösterilir; e-posta adresinizle giriş yapın.' : ''}',
          tone: SpTone.success,
          prominent: true,
          tonedBorder: true,
          // `permissionScope` is an internal code; name the flat instead.
          tip:
              'Yetki: yalnızca ${_viewModel.preview?.unitLabel ?? 'davet edildiğiniz daire'}',
        ),
      ),
      if (hasTempPassword) ...[
        const SizedBox(height: AppSpacing.lg),
        Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Geçici Giriş Şifreniz',
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: AppSpacing.sm),
              SelectableText(
                result.temporaryPassword,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: AppSpacing.md),
              SpTonalButton(
                id: 'public_registration_copy_password_button',
                label: 'Şifreyi Kopyala',
                icon: Icons.copy_outlined,
                tone: SpTone.info,
                onPressed: () => spCopyToClipboard(
                  context,
                  result.temporaryPassword,
                  successMessage: 'Geçici şifre panoya kopyalandı.',
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: AppSpacing.xl),
      testId(
        'public_registration_done_button',
        FilledButton(
          key: const Key('public_registration_done_button'),
          onPressed: widget.onDone,
          child: const Text('Giriş Ekranına Git'),
        ),
      ),
    ];
  }

  List<Widget> _buildForm(BuildContext context) {
    final isUnit = widget.target.isUnitInvite;
    final busy = _viewModel.isSubmitting;
    final missingToken = widget.target.token.trim().isEmpty;
    final error = _viewModel.errorMessage;
    final textTheme = Theme.of(context).textTheme;

    return [
      SpGuidanceCard(
        icon: isUnit ? SpIcons.personAdd : SpIcons.home,
        title: isUnit ? 'Daireye Hane Sakini Katılımı' : 'Site Sakin Başvurusu',
        message: isUnit
            ? 'Bu davet bağlantısı yalnızca ilgili daireye erişim tanımlar. Kayıt tamamlandığında doğrudan giriş bilgilerinizi alırsınız.'
            : 'Bilgilerinizi doldurarak site yöneticisinin onayına kayıt başvurusu gönderebilirsiniz.',
        tone: SpTone.info,
        tip: _invitationTip(),
      ),
      if (missingToken) ...[
        const SizedBox(height: AppSpacing.md),
        testId(
          'public_registration_missing_token_notice',
          const SpGuidanceCard(
            key: Key('public_registration_missing_token_notice'),
            icon: Icons.warning_amber_rounded,
            title: 'Davet Kodu Eksik',
            message: 'Bağlantıda davet kodu bulunamadı. Paylaşılan davet kodunu aşağıdaki alana girebilirsiniz.',
            tone: SpTone.warning,
            tonedBorder: true,
          ),
        ),
      ],
      if (error != null && error.trim().isNotEmpty) ...[
        const SizedBox(height: AppSpacing.md),
        testId(
          'public_registration_error_banner',
          SpGuidanceCard(
            key: const Key('public_registration_error_banner'),
            icon: Icons.error_outline,
            title: 'Başvuru Tamamlanamadı',
            message: error,
            tone: SpTone.danger,
            tonedBorder: true,
          ),
        ),
      ],
      const SizedBox(height: AppSpacing.lg),
      Form(
        key: _formKey,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: AppColors.surface(context),
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_viewModel.showTokenField) ...[
                testId(
                  'public_registration_token_field',
                  TextFormField(
                    key: const Key('public_registration_token_field'),
                    controller: _tokenController,
                    enabled: !busy,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    onChanged: (_) => _viewModel.clearError(),
                    validator: (v) =>
                        _validateRequired(v, 'Davet kodu gerekli.'),
                    decoration: const InputDecoration(
                      labelText: 'Davet Kodu',
                      hintText: 'ör. SP-INV-...',
                      prefixIcon: Icon(SpIcons.accessKey),
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
              if (!isUnit) ...[
                Text(
                  'İkamet Rolü',
                  style: textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    SpFilterChip(
                      id: 'public_registration_role_owner',
                      label: AppStrings.registrationOwner,
                      selected:
                          _viewModel.occupancyRole ==
                          RegistrationOccupancyRole.owner,
                      tone: SpTone.info,
                      onSelected: () {
                        if (!busy) {
                          _viewModel.setOccupancyRole(
                            RegistrationOccupancyRole.owner,
                          );
                        }
                      },
                    ),
                    SpFilterChip(
                      id: 'public_registration_role_resident',
                      label: AppStrings.registrationResident,
                      selected:
                          _viewModel.occupancyRole ==
                          RegistrationOccupancyRole.resident,
                      tone: SpTone.accent,
                      onSelected: () {
                        if (!busy) {
                          _viewModel.setOccupancyRole(
                            RegistrationOccupancyRole.resident,
                          );
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                testId(
                  'public_registration_block_field',
                  TextFormField(
                    key: const Key('public_registration_block_field'),
                    controller: _blockController,
                    enabled: !busy,
                    textInputAction: TextInputAction.next,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    onChanged: (_) => _viewModel.clearError(),
                    validator: (v) =>
                        _validateRequired(v, 'Blok bilgisi gerekli.'),
                    decoration: const InputDecoration(
                      labelText: 'Blok',
                      hintText: 'ör. B Blok',
                      prefixIcon: Icon(Icons.apartment_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: testId(
                        'public_registration_unit_no_field',
                        TextFormField(
                          key: const Key('public_registration_unit_no_field'),
                          controller: _unitNoController,
                          enabled: !busy,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.next,
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          onChanged: (_) => _viewModel.clearError(),
                          validator: _validateUnitNo,
                          decoration: const InputDecoration(
                            labelText: 'Daire No',
                            hintText: 'ör. 18',
                            prefixIcon: Icon(Icons.door_front_door_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: testId(
                        'public_registration_floor_field',
                        TextFormField(
                          key: const Key('public_registration_floor_field'),
                          controller: _floorController,
                          enabled: !busy,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                          ),
                          textInputAction: TextInputAction.next,
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          onChanged: (_) => _viewModel.clearError(),
                          validator: _validateFloor,
                          decoration: const InputDecoration(
                            labelText: 'Kat',
                            hintText: 'ör. 3',
                            helperText: 'İsteğe bağlı',
                            prefixIcon: Icon(Icons.layers_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
              ] else ...[
                testId(
                  'public_registration_relationship_field',
                  DropdownButtonFormField<String>(
                    key: const Key('public_registration_relationship_field'),
                    initialValue: HouseholdRelationship.fromValue(
                      _viewModel.relationship,
                    ).code,
                    items: householdRelationshipItems(),
                    onChanged: busy
                        ? null
                        : (val) {
                            if (val != null) _viewModel.setRelationship(val);
                          },
                    decoration: const InputDecoration(
                      labelText: 'Yakınlık Derecesi',
                      prefixIcon: Icon(Icons.family_restroom_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
              testId(
                'public_registration_full_name_field',
                TextFormField(
                  key: const Key('public_registration_full_name_field'),
                  controller: _fullNameController,
                  enabled: !busy,
                  textInputAction: TextInputAction.next,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  onChanged: (_) => _viewModel.clearError(),
                  validator: (v) => _validateRequired(v, 'Ad soyad gerekli.'),
                  decoration: const InputDecoration(
                    labelText: 'Ad Soyad',
                    hintText: 'ör. Kerem Yılmaz',
                    prefixIcon: Icon(Icons.person_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              testId(
                'public_registration_email_field',
                TextFormField(
                  key: const Key('public_registration_email_field'),
                  controller: _emailController,
                  enabled: !busy,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  onChanged: (_) => _viewModel.clearError(),
                  validator: validatePersonEmail,
                  decoration: const InputDecoration(
                    labelText: 'E-posta Adresi',
                    hintText: 'ornek@email.com',
                    prefixIcon: Icon(Icons.email_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              testId(
                'public_registration_phone_field',
                TextFormField(
                  key: const Key('public_registration_phone_field'),
                  controller: _phoneController,
                  enabled: !busy,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.done,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  onChanged: (_) => _viewModel.clearError(),
                  onFieldSubmitted: (_) {
                    if (!busy) _submit();
                  },
                  validator: (v) => validateTrMobile(v, required: !isUnit),
                  decoration: InputDecoration(
                    labelText: isUnit
                        ? 'Telefon (İsteğe bağlı)'
                        : 'Telefon Numarası',
                    hintText: '0532 123 45 67',
                    prefixIcon: const Icon(Icons.phone_outlined),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              testId(
                'public_registration_submit_button',
                FilledButton(
                  key: const Key('public_registration_submit_button'),
                  onPressed: busy ? null : _submit,
                  child: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(isUnit ? 'Kaydı Tamamla' : 'Başvuruyu Gönder'),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      Center(
        child: testId(
          'public_registration_back_to_login',
          TextButton(
            key: const Key('public_registration_back_to_login'),
            onPressed: busy ? null : widget.onDone,
            child: const Text('Giriş ekranına dön'),
          ),
        ),
      ),
    ];
  }
}
