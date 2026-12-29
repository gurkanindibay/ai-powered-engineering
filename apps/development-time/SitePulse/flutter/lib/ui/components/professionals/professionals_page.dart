import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_status_badge.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/person_directory_models.dart';
import 'package:sitepulse_domain/domain/models/professional_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import 'package:sitepulse_domain/domain/repositories/professional_repository.dart';

import '../site_today.dart';
import '../../../repository_registry.dart';
import '../../../testing/test_id.dart';
import '../../design_system/sp_feedback.dart';
import '../../residents/sp_person_field.dart';
import '../app_fullscreen_page.dart';
import '../sp_effective_date_field.dart';
import '../step_up_prompt.dart';

const _stepUpReason =
    'Muhasebeci ve denetçi erişimi sitenin mali kayıtlarını açar. Devam etmek için şifrenizi doğrulayın; işlem denetim kaydına yazılır.';

/// Runs [action], asking for the password once when the server wants it.
/// Returns false when the user did not verify.
Future<bool> _withStepUp(
  BuildContext context,
  Future<void> Function() action, {
  AuthSecurityRepository? security,
}) async {
  try {
    await action();
  } on ApiException catch (error) {
    if (error.code != 'STEP_UP_REQUIRED' || !context.mounted) rethrow;
    final verified = await showStepUpPrompt(
      context,
      reason: _stepUpReason,
      repository: security,
    );
    if (!verified) return false;
    await action();
  }
  return true;
}

/// The site manager's list of accountants and auditors (#1056).
class ProfessionalsPage extends StatefulWidget {
  const ProfessionalsPage({
    super.key,
    this.repository,
    this.security,
    this.people,
  });

  final ProfessionalRepository? repository;
  final AuthSecurityRepository? security;
  final PersonRepository? people;

  @override
  State<ProfessionalsPage> createState() => _ProfessionalsPageState();
}

class _ProfessionalsPageState extends State<ProfessionalsPage> {
  late final ProfessionalRepository _repository =
      widget.repository ?? RepositoryRegistry.professionals();
  List<ProfessionalAccount> _accounts = const [];
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final accounts = await _repository.list();
      if (mounted) setState(() => _accounts = accounts);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _change(
    Future<void> Function() action,
    String Function() done,
  ) async {
    try {
      final ran = await _withStepUp(context, action, security: widget.security);
      if (!ran || !mounted) return;
      SpToast.success(context, done());
      await _load();
    } catch (error) {
      if (mounted) SpToast.exception(context, error);
    }
  }

  Future<void> _invite() async {
    final invited = await AppFullscreenPage.push<bool>(
      context: context,
      builder: (_) => InviteProfessionalPage(
        repository: _repository,
        security: widget.security,
        people: widget.people,
      ),
    );
    if (invited == true) await _load();
  }

  Future<void> _resend(ProfessionalAccount account) {
    var sent = false;
    return _change(
      () async => sent = await _repository.resend(account.userId, account.role),
      () => sent
          ? 'Etkinleştirme bağlantısı yeniden gönderildi.'
          : 'Bağlantı e-postası gönderilemedi. Daha sonra tekrar deneyin.',
    );
  }

  Future<void> _remove(ProfessionalAccount account) async {
    final confirmed = await showSpConfirmDialog(
      context,
      title: '${account.fullName} kaldırılsın mı?',
      message:
          '${account.role.displayName} olarak bu siteye erişimi hemen sona erer, açık oturumları kapatılır. Geçmiş kayıtlar silinmez.',
      confirmLabel: 'Kaldır',
      destructive: true,
    );
    if (!confirmed) return;
    await _change(
      () => _repository.remove(account.userId, account.role),
      () => 'Erişim kaldırıldı.',
    );
  }

  Future<void> _recordAgreement(ProfessionalAccount account) async {
    final agreement = await AppFullscreenPage.push<DataAgreement>(
      context: context,
      builder: (_) => DataAgreementPage(accountant: account.fullName),
    );
    if (agreement == null) return;
    await _change(
      () => _repository.recordAgreement(account.userId, agreement),
      () => 'Veri işleme sözleşmesi kaydedildi.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppFullscreenPage(
      title: 'Muhasebeci ve denetçi',
      subtitle: 'Bu sitenin mali kayıtlarına erişenler',
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          testId(
            'btn_invite_professional',
            FilledButton.icon(
              key: const Key('btn_invite_professional'),
              onPressed: _invite,
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: const Text('Davet et'),
            ),
          ),
        ],
      ),
      child: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_failed) {
      return Column(
        children: [
          const Text('Liste yüklenemedi.'),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton(onPressed: _load, child: const Text('Tekrar dene')),
        ],
      );
    }
    if (_accounts.isEmpty) {
      return testId(
        'professionals_empty',
        const Text(
          'Henüz muhasebeci veya denetçi yok. Davet ettiğiniz kişi şifresini e-postasına gelen bağlantıyla kendi belirler.',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final account in _accounts) _card(context, account)],
    );
  }

  Widget _card(BuildContext context, ProfessionalAccount account) {
    final role = account.role == UserRole.accountant ? 'accountant' : 'auditor';
    final id = 'professional_${role}_${account.email}';
    return testId(
      id,
      Card(
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                account.fullName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(
                account.email,
                style: TextStyle(color: AppColors.textSecondary(context)),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  SpStatusBadge(label: account.role.displayName),
                  if (!account.activated)
                    const SpStatusBadge(
                      label: 'Davet bekliyor',
                      tone: SpTone.warning,
                    ),
                  if (!account.hasAccess)
                    const SpStatusBadge(
                      label: 'Sözleşme eksik · erişim yok',
                      tone: SpTone.danger,
                    ),
                  if (account.agreement != null)
                    SpStatusBadge(
                      label: 'Sözleşme ${account.agreement!.reference}',
                      tone: SpTone.success,
                    ),
                ],
              ),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  if (account.role == UserRole.accountant)
                    testId(
                      'btn_record_agreement_${account.email}',
                      TextButton(
                        onPressed: () => _recordAgreement(account),
                        child: Text(
                          account.agreement == null
                              ? 'Sözleşmeyi kaydet'
                              : 'Sözleşmeyi güncelle',
                        ),
                      ),
                    ),
                  if (!account.activated)
                    testId(
                      'btn_resend_${role}_${account.email}',
                      TextButton(
                        onPressed: () => _resend(account),
                        child: const Text('Bağlantıyı yeniden gönder'),
                      ),
                    ),
                  testId(
                    'btn_remove_${role}_${account.email}',
                    TextButton(
                      onPressed: () => _remove(account),
                      child: const Text('Kaldır'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Invites a person from the site's directory (or a new card) as accountant or
/// auditor; the invitation goes to the e-mail on the card.
class InviteProfessionalPage extends StatefulWidget {
  const InviteProfessionalPage({
    super.key,
    required this.repository,
    this.security,
    this.people,
    this.initialPerson,
  });

  final ProfessionalRepository repository;
  final AuthSecurityRepository? security;
  final PersonRepository? people;
  final PersonSummary? initialPerson;

  @override
  State<InviteProfessionalPage> createState() => _InviteProfessionalPageState();
}

class _InviteProfessionalPageState extends State<InviteProfessionalPage> {
  late final PersonRepository _people =
      widget.people ?? RepositoryRegistry.person();
  final _reference = TextEditingController();
  late PersonSummary? _person = widget.initialPerson;
  UserRole _role = UserRole.accountant;
  DateTime _signedOn = DateUtils.dateOnly(DateTime.now());
  DateTime? _siteToday;
  bool _signedOnPicked = false;

  @override
  void initState() {
    super.initState();
    _applySiteToday();
  }

  Future<void> _applySiteToday() async {
    final today = await loadSiteToday();
    if (today == null || !mounted) return;
    setState(() {
      _siteToday = today;
      if (!_signedOnPicked) _signedOn = today;
    });
  }
  bool _busy = false;

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  bool get _hasEmail => _person?.email.contains('@') ?? false;

  Future<void> _submit() async {
    final person = _person;
    if (person == null || !_hasEmail) return;
    setState(() => _busy = true);
    final reference = _reference.text.trim();
    var sent = false;
    try {
      final ran = await _withStepUp(context, () async {
        sent = await widget.repository.invite(
          email: person.email,
          fullName: person.fullName,
          role: _role,
          agreement: _role == UserRole.accountant && reference.isNotEmpty
              ? DataAgreement(signedOn: _signedOn, reference: reference)
              : null,
        );
      }, security: widget.security);
      if (!ran || !mounted) return;
      sent
          ? SpToast.success(context, 'Davet gönderildi.')
          : SpToast.warning(
              context,
              'Davet kaydedildi ancak e-posta gönderilemedi.',
            );
      Navigator.pop(context, true);
    } catch (error) {
      if (mounted) SpToast.exception(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppFullscreenPage(
      title: 'Davet et',
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          testId(
            'btn_send_invitation',
            FilledButton(
              key: const Key('btn_send_invitation'),
              onPressed: _busy || !_hasEmail ? null : _submit,
              child: const Text('Daveti gönder'),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final role in const [UserRole.accountant, UserRole.auditor])
                testId(
                  'invite_role_${role.name}',
                  ChoiceChip(
                    label: Text(role.displayName),
                    selected: _role == role,
                    onSelected: (_) => setState(() => _role = role),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          SpPersonField(
            repository: _people,
            initialPerson: widget.initialPerson,
            onChanged: (_) {},
            onResolved: (person) => setState(() => _person = person),
          ),
          if (_person != null && !_hasEmail) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Bu kişi kartında e-posta yok. Davet için önce karta e-posta ekleyin.',
              style: TextStyle(color: SpTone.danger.foreground(context)),
            ),
          ],
          if (_role == UserRole.accountant) ...[
            const SizedBox(height: AppSpacing.lg),
            const Text(
              'Muhasebeci, veri işleme sözleşmesi kaydedilene kadar siteye erişemez. Henüz imzalanmadıysa boş bırakın.',
            ),
            const SizedBox(height: AppSpacing.md),
            testId(
              'invite_agreement_reference',
              TextFormField(
                key: const Key('invite_agreement_reference'),
                controller: _reference,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Sözleşme numarası (isteğe bağlı)',
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SpEffectiveDateField(
              label: 'Sözleşme imza tarihi',
              value: _signedOn,
              lastDate: _siteToday,
              onChanged: (date) => setState(() {
                _signedOnPicked = true;
                _signedOn = date;
              }),
            ),
          ],
        ],
      ),
    );
  }
}

/// The signed data processing agreement of one accountant.
class DataAgreementPage extends StatefulWidget {
  const DataAgreementPage({super.key, required this.accountant});

  final String accountant;

  @override
  State<DataAgreementPage> createState() => _DataAgreementPageState();
}

class _DataAgreementPageState extends State<DataAgreementPage> {
  final _form = GlobalKey<FormState>();
  final _reference = TextEditingController();
  DateTime _signedOn = DateUtils.dateOnly(DateTime.now());
  DateTime? _siteToday;
  bool _signedOnPicked = false;

  @override
  void initState() {
    super.initState();
    _applySiteToday();
  }

  Future<void> _applySiteToday() async {
    final today = await loadSiteToday();
    if (today == null || !mounted) return;
    setState(() {
      _siteToday = today;
      if (!_signedOnPicked) _signedOn = today;
    });
  }

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppFullscreenPage(
      title: 'Veri işleme sözleşmesi',
      subtitle: widget.accountant,
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          testId(
            'btn_save_agreement',
            FilledButton(
              key: const Key('btn_save_agreement'),
              onPressed: () {
                if (!_form.currentState!.validate()) return;
                Navigator.pop(
                  context,
                  DataAgreement(
                    signedOn: _signedOn,
                    reference: _reference.text.trim(),
                  ),
                );
              },
              child: const Text('Kaydet'),
            ),
          ),
        ],
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            testId(
              'agreement_reference',
              TextFormField(
                key: const Key('agreement_reference'),
                controller: _reference,
                decoration: const InputDecoration(
                  labelText: 'Sözleşme numarası',
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Sözleşme numarası zorunludur.'
                    : null,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SpEffectiveDateField(
              label: 'İmza tarihi',
              value: _signedOn,
              lastDate: _siteToday,
              onChanged: (date) => setState(() {
                _signedOnPicked = true;
                _signedOn = date;
              }),
            ),
          ],
        ),
      ),
    );
  }
}
