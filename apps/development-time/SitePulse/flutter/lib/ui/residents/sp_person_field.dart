import 'package:flutter/material.dart';

import 'package:sitepulse_domain/domain/models/person_ref.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import 'sp_person_card.dart';
import 'sp_person_form.dart';
import 'sp_person_picker.dart';

/// A reusable form field that chooses an existing person or creates a card.
class SpPersonField extends StatefulWidget {
  final PersonRepository repository;
  final String? roleContext;
  final String? unitId;
  final PersonRef? value;
  final PersonSummary? initialPerson;
  final ValueChanged<PersonRef?> onChanged;
  final VoidCallback? onOpenPerson;
  final ValueChanged<PersonSummary>? onResolved;
  final String id;
  final String? errorText;

  /// Asks for the e-mail of a chosen or new person that has none.
  final bool requireEmail;

  const SpPersonField({
    super.key,
    required this.repository,
    required this.onChanged,
    this.roleContext,
    this.unitId,
    this.value,
    this.initialPerson,
    this.onOpenPerson,
    this.onResolved,
    this.id = 'sp_person_field',
    this.errorText,
    this.requireEmail = false,
  });

  @override
  State<SpPersonField> createState() => _SpPersonFieldState();
}

class _SpPersonFieldState extends State<SpPersonField> {
  PersonSummary? _person;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _person = widget.initialPerson;
    _loadCurrent();
  }

  @override
  void didUpdateWidget(covariant SpPersonField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value?.personId != widget.value?.personId) _loadCurrent();
  }

  Future<void> _loadCurrent() async {
    final id = widget.value?.personId;
    if (id == null || _person?.personId == id) return;
    setState(() => _loading = true);
    try {
      final person = await widget.repository.getById(id);
      if (mounted) {
        setState(() {
          _person = person;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _choose() async {
    final selected = await showSpPersonPicker(
      context: context,
      repository: widget.repository,
      roleContext: widget.roleContext,
      unitId: widget.unitId,
      requireEmail: widget.requireEmail,
    );
    if (!mounted || selected == null) return;
    final personId = selected.personId;
    if (personId == null) return;
    setState(() => _loading = true);
    try {
      var person = await widget.repository.getById(personId);
      if (!mounted) return;
      if (widget.requireEmail && (person?.email ?? '').trim().isEmpty) {
        person = await AppFullscreenPage.push<PersonSummary>(
          context: context,
          builder: (_) => SpPersonForm(
            repository: widget.repository,
            person: person,
            requireEmail: true,
          ),
        );
        if (!mounted) return;
      }
      if (person == null) {
        setState(() => _loading = false);
        return;
      }
      setState(() {
        _person = person;
        _loading = false;
      });
      widget.onResolved?.call(person);
      // The edit form may hand back a duplicate candidate instead.
      final chosenId = person.personId;
      widget.onChanged(
        chosenId == personId ? selected : PersonRef.existing(chosenId),
      );
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_person != null)
        SpPersonCard(
          id: '${widget.id}_card',
          person: _person!,
          size: SpPersonCardSize.compact,
          onTap: widget.onOpenPerson,
        )
      else
        testId(
          widget.id,
          OutlinedButton.icon(
            key: Key(widget.id),
            onPressed: _loading ? null : _choose,
            icon: const Icon(Icons.person_search_outlined),
            label: Text(_loading ? 'Kişi yükleniyor…' : 'Kişi seç veya ekle'),
          ),
        ),
      if (_person != null)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _choose,
            icon: const Icon(Icons.swap_horiz),
            label: const Text('Değiştir'),
          ),
        ),
      if (widget.errorText != null)
        InputDecorator(
          decoration: InputDecoration(
            errorText: widget.errorText,
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.zero,
          ),
          child: const SizedBox.shrink(),
        ),
    ],
  );
}
