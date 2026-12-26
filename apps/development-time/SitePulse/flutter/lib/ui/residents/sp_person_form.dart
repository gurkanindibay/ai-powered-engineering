import 'dart:async';

import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import '../../l10n/app_strings.dart';

/// The only person component that owns editable identity fields.
class SpPersonForm extends StatefulWidget {
  final PersonRepository repository;
  final PersonSummary? person;
  final String initialQuery;
  final ValueChanged<PersonSummary>? onSaved;

  /// Set where the person will get a login, such as a flat assignment.
  final bool requireEmail;

  const SpPersonForm({
    super.key,
    required this.repository,
    this.person,
    this.initialQuery = '',
    this.onSaved,
    this.requireEmail = false,
  });

  @override
  State<SpPersonForm> createState() => _SpPersonFormState();
}

class _SpPersonFormState extends State<SpPersonForm> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final String _initialName;
  late final String _initialPhone;
  late final String _initialEmail;
  Timer? _duplicateTimer;
  List<DuplicateCandidate> _duplicates = [];
  String? _error;
  bool _saving = false;
  bool _checkingDuplicates = false;
  bool _confirmDistinct = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    final person = widget.person;
    final query = widget.initialQuery.trim();
    final digitsOnly =
        query.isNotEmpty &&
        query.replaceAll(RegExp(r'\D'), '').length == query.length;
    _name = TextEditingController(
      text:
          person?.fullName ?? (query.contains('@') || digitsOnly ? '' : query),
    );
    _phone = TextEditingController(
      text: person?.phone ?? (digitsOnly ? query : ''),
    );
    _email = TextEditingController(
      text: person?.email ?? (query.contains('@') ? query : ''),
    );
    _initialName = _name.text.trim();
    _initialPhone = _phone.text.trim();
    _initialEmail = _email.text.trim();
    if (person == null && query.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkDuplicates());
    }
  }

  @override
  void dispose() {
    _duplicateTimer?.cancel();
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  void _checkDuplicates() {
    _duplicateTimer?.cancel();
    final request = ++_request;
    final fullName = _name.text.trim();
    if (_name.text.trim().isEmpty) {
      setState(() {
        _duplicates = [];
        _checkingDuplicates = false;
      });
      return;
    }
    final email = _email.text.trim();
    final phone = _phone.text.trim();
    setState(() {
      _duplicates = [];
      _checkingDuplicates = true;
    });
    _duplicateTimer = Timer(const Duration(milliseconds: 350), () async {
      try {
        final found = await widget.repository.findDuplicates(
          fullName: fullName,
          email: email.isEmpty ? null : email,
          phone: phone.isEmpty ? null : phone,
          excludePersonId: widget.person?.personId,
        );
        if (mounted && request == _request) {
          setState(() {
            _duplicates = found;
            _checkingDuplicates = false;
          });
        }
      } catch (_) {
        if (mounted && request == _request) {
          setState(() => _checkingDuplicates = false);
        }
      }
    });
  }

  bool _lacksRequiredEmail(DuplicateCandidate candidate) =>
      widget.requireEmail && candidate.person.email.trim().isEmpty;

  Future<void> _save() async {
    if (_checkingDuplicates) {
      setState(
        () => _error = 'Benzer kişi kontrolünün tamamlanmasını bekleyin.',
      );
      return;
    }
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Ad soyad gerekli.');
      return;
    }
    if (widget.requireEmail && _email.text.trim().isEmpty) {
      setState(() => _error = 'Daire ataması için e-posta gerekli.');
      return;
    }
    if (_duplicates.any(
      (candidate) => candidate.reasons.any((reason) => reason == 'SAME_EMAIL'),
    )) {
      setState(
        () => _error =
            'Bu e-posta başka bir kişide kayıtlı. Mevcut kişiyi seçin.',
      );
      return;
    }
    if (_duplicates.isNotEmpty && !_confirmDistinct) {
      setState(
        () => _error = 'Benzer kişi bulundu. Mevcut kişiyi kullanın veya farklı kişi olduğunu onaylayın.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final person = widget.person == null
          ? await widget.repository.create(
              fullName: _name.text.trim(),
              phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
              email: _email.text.trim().isEmpty ? null : _email.text.trim(),
              confirmDistinct: _confirmDistinct,
            )
          : await widget.repository.update(
              widget.person!.personId,
              version: widget.person!.version,
              fullName: _name.text.trim(),
              phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
              email: _email.text.trim().isEmpty ? null : _email.text.trim(),
            );
      if (!mounted) return;
      widget.onSaved?.call(person);
      Navigator.pop(context, person);
    } catch (error) {
      if (mounted) setState(() => _error = AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool get _isDirty =>
      _name.text.trim() != _initialName ||
      _phone.text.trim() != _initialPhone ||
      _email.text.trim() != _initialEmail;

  Future<bool> _confirmDiscardIfDirty() async {
    if (!_isDirty || _saving) return true;
    final confirmed = await AppFullscreenPage.pushConfirmation(
      context: context,
      title: 'Kaydedilmemiş değişiklikler',
      message: 'Girdiğiniz bilgiler henüz kaydedilmedi. Çıkmak istediğinize emin misiniz?',
      confirmLabel: 'Değişiklikleri sil',
      cancelLabel: 'Formda kal',
      confirmId: 'discard_changes_confirm_btn',
      cancelId: 'discard_changes_cancel_btn',
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      final discard = await _confirmDiscardIfDirty();
      if (discard && context.mounted) {
        Navigator.pop(context);
      }
    },
    child: AppFullscreenPage(
    title: widget.person == null ? 'Yeni kişi' : 'Kişiyi düzenle',
    subtitle: widget.person == null
        ? 'Yeni kayıt oluşturmadan önce benzer kişileri kontrol edin.'
        : null,
    bottomBar: AppFullscreenPage.buildBottomBar(
      context: context,
      children: [
        OutlinedButton(
          onPressed: _saving ? null : () => Navigator.maybePop(context),
          child: const Text('Geri dön'),
        ),
        testId(
          'person_form_save',
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Kaydediliyor…' : 'Kaydet'),
          ),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        testId(
          'person_form_name',
          TextFormField(
            textInputAction: TextInputAction.next,
            key: const Key('person_form_name'),
            controller: _name,
            onChanged: (_) => _checkDuplicates(),
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Ad soyad',
              prefixIcon: Icon(Icons.person_outline),
            ),
          ),
        ),
        const SizedBox(height: 12),
        testId(
          'person_form_phone',
          TextFormField(
            textInputAction: TextInputAction.next,
            key: const Key('person_form_phone'),
            controller: _phone,
            onChanged: (_) => _checkDuplicates(),
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Telefon',
              prefixIcon: Icon(Icons.phone_outlined),
            ),
          ),
        ),
        const SizedBox(height: 12),
        testId(
          'person_form_email',
          TextFormField(
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _saving ? null : _save(),
            key: const Key('person_form_email'),
            controller: _email,
            onChanged: (_) => _checkDuplicates(),
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: widget.requireEmail ? 'E-posta *' : 'E-posta',
              prefixIcon: const Icon(Icons.email_outlined),
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (_checkingDuplicates)
          testId(
            'person_form_checking',
            const LinearProgressIndicator(
              semanticsLabel: 'Benzer kişiler aranıyor',
            ),
          ),
        for (final candidate in _duplicates)
          ListTile(
            leading: const Icon(Icons.person_search_outlined),
            title: Text(candidate.person.fullName),
            subtitle: Text(
              _lacksRequiredEmail(candidate)
                  ? 'Benzerlik: ${candidate.reasonText}. E-posta kayıtlı değil; '
                        'kişiyi aramadan seçip e-posta ekleyin.'
                  : 'Benzerlik: ${candidate.reasonText}',
            ),
            trailing: testId(
              'person_form_use_${candidate.person.personId}',
              TextButton(
                onPressed: _lacksRequiredEmail(candidate)
                    ? null
                    : () => Navigator.pop(context, candidate.person),
                child: const Text('Kullan'),
              ),
            ),
          ),
        if (_duplicates.isNotEmpty &&
            !_duplicates.any((c) => c.reasons.contains('SAME_EMAIL')))
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _confirmDistinct,
            onChanged: (value) =>
                setState(() => _confirmDistinct = value ?? false),
            title: const Text('Bu farklı bir kişi'),
            subtitle: const Text('Bu tercih kaydedilir ve denetlenebilir.'),
          ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          SpGuidanceCard(
            icon: Icons.error_outline,
            title: 'Kayıt yapılamadı',
            message: _error!,
            tone: SpTone.danger,
          ),
        ],
      ],
    ),
    ),
  );
}
