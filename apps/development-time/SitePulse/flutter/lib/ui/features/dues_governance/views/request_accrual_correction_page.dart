import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse/testing/test_id.dart';
import 'package:sitepulse/ui/components/app_fullscreen_page.dart';
import 'package:sitepulse/ui/components/sp_dialog_pages.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse/ui/residents/sp_person_picker.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_semantics.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/accrual_correction.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';

import 'package:sitepulse/ui/components/year_close/year_close_labels.dart';

import 'correction_impact.dart';
import 'correction_kind_hint.dart';
import 'correction_due_options.dart';
import '../view_models/accrual_corrections_view_model.dart';
/// Full-screen form for submitting an accrual correction request
/// (`POST /api/v1/accrual-corrections`), including `RESPONSIBILITY_TRANSFER`.
class RequestAccrualCorrectionPage extends StatefulWidget {
  final AccrualCorrectionsViewModel viewModel;
  final PersonRepository? personRepository;
  final String? initialUnitId;
  final String? initialDueId;
  final AccrualCorrectionKind? initialKind;
  final Decimal? initialMaxPrincipal;

  const RequestAccrualCorrectionPage({
    super.key,
    required this.viewModel,
    this.personRepository,
    this.initialUnitId,
    this.initialDueId,
    this.initialKind,
    this.initialMaxPrincipal,
  });

  @override
  State<RequestAccrualCorrectionPage> createState() =>
      _RequestAccrualCorrectionPageState();
}

class _ShareDraft {
  String debtorType;
  final TextEditingController amountCtrl;
  int? liablePersonId;
  String? personLabel;
  int personLookupEpoch = 0;
  DateTime? dueDate;

  _ShareDraft({
    this.debtorType = 'OWNER',
  }) : amountCtrl = TextEditingController();

  void dispose() => amountCtrl.dispose();
}

class _RequestAccrualCorrectionPageState
    extends State<RequestAccrualCorrectionPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _dueIdCtrl;
  final _amountCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();

  late AccrualCorrectionKind _kind;
  Decimal? _maxOriginalPrincipal;
  String? _selectedUnitId;
  String? _selectedDueSummary;
  Decimal? _selectedOutstanding;
  Decimal? _selectedLateFee;
  Decimal? _selectedPaid;
  Decimal? _selectedPaidPenalty;
  String? _newDebtorType;
  DateTime? _dueDate;
  bool _loadingPicker = false;
  bool _submitting = false;
  bool _submitAttempted = false;
  final List<_ShareDraft> _shares = [];

  @override
  void initState() {
    super.initState();
    _dueIdCtrl = TextEditingController(text: widget.initialDueId ?? '');
    _describeInitialDue();
    _kind = widget.initialKind ?? AccrualCorrectionKind.creditNote;
    _maxOriginalPrincipal = widget.initialMaxPrincipal;
    _selectedUnitId = widget.initialUnitId;
    _syncShareMinimums();
  }

  @override
  void dispose() {
    _dueIdCtrl.dispose();
    _amountCtrl.dispose();
    _reasonCtrl.dispose();
    for (final s in _shares) {
      s.dispose();
    }
    super.dispose();
  }

  int get _minShares => switch (_kind) {
    AccrualCorrectionKind.splitReissue => 2,
    AccrualCorrectionKind.responsibilityTransfer => 1,
    _ => 0,
  };

  void _syncShareMinimums() {
    while (_shares.length < _minShares) {
      _shares.add(
        _ShareDraft(
          debtorType: _shares.isEmpty ? 'OWNER' : 'TENANT',
        ),
      );
    }
  }

  Future<void> _pickKind() async {
    final chosen = await showSpSelection<AccrualCorrectionKind>(
      context: context,
      title: 'Düzeltme Türü',
      options: AccrualCorrectionKind.values,
      labelOf: (k) => k.labelTr,
      selected: _kind,
      idOf: (k) => 'correction_kind_option_${k.apiValue}',
    );
    if (chosen == null || chosen == _kind) return;
    setState(() {
      _kind = chosen;
      _amountCtrl.clear();
      _submitAttempted = false;
      for (final share in _shares) {
        share.amountCtrl.clear();
      }
      _syncShareMinimums();
    });
  }

  Future<void> _pickUnitAndDue() async {
    if (_loadingPicker) return;
    setState(() => _loadingPicker = true);
    try {
      final units = await widget.viewModel.loadUnits();
      if (!mounted) return;
      if (units.isEmpty) {
        SpToast.warning(context, 'Kayıtlı daire bulunamadı.');
        return;
      }
      final unit = await showSpSelection<HomeOwnerItem>(
        context: context,
        title: 'Daire Seçin',
        options: units,
        labelOf: (u) => [
          unitLabel(u.block, u.unitNo),
          if (u.ownerFullName.trim().isNotEmpty) 'Malik: ${u.ownerFullName}',
          if ((u.tenantFullName ?? '').trim().isNotEmpty) 'Kiracı: ${u.tenantFullName}',
        ].join(' · '),
        idOf: (u) => 'correction_unit_${u.unitId}',
      );
      if (unit == null || !mounted) return;

      final statement = await widget.viewModel.loadUnitStatement(unit.unitId);
      if (!mounted) return;
      final options = dueOptionsOf(statement);
      if (options.isEmpty) {
        SpToast.info(
          context,
          '${statement.unitLabel} için borç kaydı bulunamadı.',
        );
        return;
      }
      final selected = await showSpSelection<DueOption>(
        context: context,
        title: '${statement.unitLabel} · Borç Seçin',
        options: options,
        labelOf: (o) =>
            '${o.period} · ${o.debtorType == 'TENANT' ? 'Kiracı' : 'Malik'} '
            '(${o.debtorName}) · ${o.outstanding == null ? 'Ödendi' : formatTry(o.outstanding!)}'
            '${o.periodStatus == null ? '' : ' · ${monthStateLabel(o.periodStatus)}'}',
        idOf: (o) => 'correction_due_option_${o.dueId}',
      );
      if (selected == null || !mounted) return;
      setState(() {
        _selectedUnitId = unit.unitId;
        _dueIdCtrl.text = selected.dueId;
        _maxOriginalPrincipal = selected.principal;
        _selectedOutstanding = selected.outstanding;
        _selectedLateFee = selected.lateFee;
        _selectedPaid = selected.paid;
        _selectedPaidPenalty = selected.paidPenalty;
        _selectedDueSummary = _summaryOf(selected);
        _clearSharePersonSelections();
      });
    } catch (error) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _loadingPicker = false);
    }
  }

  String _summaryOf(DueOption due) =>
      '${due.unitLabel} · ${due.period} · '
      '${due.debtorType == 'TENANT' ? 'Kiracı' : 'Malik'}: ${due.debtorName} · '
      '${due.outstanding == null ? 'Ödendi' : 'Kalan anapara ${formatTry(due.outstanding!)}'}';

  /// Describes the debt a dispute opened this form with.
  Future<void> _describeInitialDue() async {
    final unitId = widget.initialUnitId;
    final dueId = widget.initialDueId;
    if (unitId == null || dueId == null) return;
    try {
      final statement = await widget.viewModel.loadUnitStatement(unitId);
      final due = dueOptionsOf(
        statement,
      ).where((o) => o.dueId == dueId).firstOrNull;
      if (!mounted || due == null || _dueIdCtrl.text != dueId) return;
      setState(() {
        _maxOriginalPrincipal ??= due.principal;
        _selectedOutstanding = due.outstanding;
        _selectedLateFee = due.lateFee;
        _selectedPaid = due.paid;
        _selectedPaidPenalty = due.paidPenalty;
        _selectedDueSummary = _summaryOf(due);
      });
    } catch (error) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    }
  }

  Future<void> _pickCommonDueDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? now,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year + 3, 12, 31),
    );
    if (picked != null) setState(() => _dueDate = picked);
  }

  Future<void> _pickNewDebtorType() async {
    final chosen = await showSpSelection<String>(
      context: context,
      title: 'Yeni Borçlu Rolü',
      options: const ['UNCHANGED', 'OWNER', 'TENANT'],
      labelOf: (v) => switch (v) {
        'OWNER' => 'Kat Maliki',
        'TENANT' => 'Kiracı',
        _ => 'Değiştirme (mevcut rol korunsun)',
      },
      selected: _newDebtorType ?? 'UNCHANGED',
      idOf: (v) => 'correction_new_debtor_$v',
    );
    if (chosen == null) return;
    setState(() => _newDebtorType = chosen == 'UNCHANGED' ? null : chosen);
  }

  Future<void> _pickShareDebtor(_ShareDraft draft) async {
    final chosen = await showSpSelection<String>(
      context: context,
      title: 'Pay Borçlu Rolü',
      options: const ['OWNER', 'TENANT'],
      labelOf: (v) => v == 'TENANT' ? 'Kiracı' : 'Kat Maliki',
      selected: draft.debtorType,
      idOf: (v) => 'share_debtor_option_$v',
    );
    if (chosen != null) setState(() => draft.debtorType = chosen);
  }

  void _clearSharePersonSelections() {
    for (final share in _shares) {
      share.personLookupEpoch++;
      share.liablePersonId = null;
      share.personLabel = null;
    }
  }

  Future<void> _pickSharePerson(_ShareDraft draft) async {
    final repo = widget.personRepository;
    if (repo == null) return;
    // Use site-scoped directory search without role-assignment eligibility so
    // existing unit owners/tenants remain selectable for responsibility shares.
    final ref = await showSpPersonPicker(
      context: context,
      repository: repo,
    );
    if (!mounted || ref == null || ref.personId == null || !_shares.contains(draft)) {
      return;
    }
    final pickedId = ref.personId!;
    final lookupEpoch = ++draft.personLookupEpoch;
    setState(() {
      draft.liablePersonId = pickedId;
      draft.personLabel = 'Seçilen kişi';
    });
    try {
      final person = await repo.getById(pickedId);
      if (!mounted ||
          !_shares.contains(draft) ||
          draft.personLookupEpoch != lookupEpoch ||
          draft.liablePersonId != pickedId) {
        return;
      }
      if (person != null && person.fullName.trim().isNotEmpty) {
        setState(() {
          draft.personLabel = person.fullName;
        });
      }
    } catch (_) {
      // Keep the picker's label if the detail lookup fails.
    }
  }

  Future<void> _pickShareDueDate(_ShareDraft draft) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: draft.dueDate ?? _dueDate ?? now,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year + 3, 12, 31),
    );
    if (picked != null) setState(() => draft.dueDate = picked);
  }

  Decimal? get _sharesTotal {
    if (!_kind.usesReplacementShares) return null;
    var sum = Decimal.zero;
    for (final s in _shares) {
      final input = MoneyInput.parse(s.amountCtrl.text);
      final parsed = input.amount;
      if (parsed == null || parsed <= Decimal.zero || input.hasSubKurusDigits) {
        return null;
      }
      sum += parsed;
    }
    return sum;
  }

  String? _validateShares() {
    if (_shares.length < _minShares) {
      return 'En az $_minShares sorumluluk payı eklemelisiniz.';
    }
    final roleCounts = <String, int>{};
    for (final s in _shares) {
      roleCounts[s.debtorType] = (roleCounts[s.debtorType] ?? 0) + 1;
    }
    final seen = <(String, int?)>{};
    var sum = Decimal.zero;
    for (final s in _shares) {
      final amt = MoneyInput.parse(s.amountCtrl.text).amount;
      if (amt == null || amt <= Decimal.zero) {
        return 'Tüm pay tutarları pozitif olmalıdır.';
      }
      if ((roleCounts[s.debtorType] ?? 0) > 1 && s.liablePersonId == null) {
        return 'Aynı borçlu rolündeki paylar için sorumlu kişi seçilmelidir.';
      }
      if (!seen.add((s.debtorType, s.liablePersonId))) {
        return 'Paylar farklı rol veya farklı kişi olmalıdır.';
      }
      sum += amt;
    }
    if (_maxOriginalPrincipal != null && sum > _maxOriginalPrincipal!) {
      return 'Pay toplamı orijinal anaparayı (${formatTry(_maxOriginalPrincipal!)}) aşamaz.';
    }
    return null;
  }

  Future<void> _submit() async {
    // After a first submit, errors follow every later value change.
    setState(() => _submitAttempted = true);
    if (!_formKey.currentState!.validate()) return;
    if (_kind.usesReplacementShares) {
      final shareError = _validateShares();
      if (shareError != null) {
        SpToast.error(context, shareError);
        return;
      }
    }

    Decimal? scalarAmount;
    if (_kind.requiresScalarAmount) {
      scalarAmount = MoneyInput.parse(_amountCtrl.text).amount;
    }

    final input = RequestAccrualCorrectionInput(
      dueId: _dueIdCtrl.text.trim(),
      kind: _kind,
      amount: scalarAmount,
      dueDate: _kind == AccrualCorrectionKind.reissue || _kind.usesReplacementShares
          ? _dueDate
          : null,
      debtorType: _kind == AccrualCorrectionKind.reissue ? _newDebtorType : null,
      replacementShares: _kind.usesReplacementShares
          ? [
              for (final s in _shares)
                CorrectionReplacementShare(
                  debtorType: s.debtorType,
                  amount: MoneyInput.parse(s.amountCtrl.text).amount!,
                  liablePersonId: s.liablePersonId,
                  dueDate: s.dueDate,
                ),
            ]
          : const [],
      reason: _reasonCtrl.text.trim(),
    );

    setState(() => _submitting = true);
    try {
      final created = await widget.viewModel.requestCorrection(input);
      if (!mounted) return;
      SpToast.success(context, 'Tahakkuk düzeltme talebi gönderildi. Onay: site yöneticisi veya muhasebeci.');
      Navigator.pop(context, created);
    } catch (error) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final dayFmt = DateFormat('dd.MM.yyyy');
    final sharesSum = _sharesTotal;

    return AppFullscreenPage(
      title: 'Yeni Tahakkuk Düzeltme Talebi',
      subtitle: 'Dört göz veya tek yönetici onayına gönderilir',
      icon: Icon(
        Icons.edit_note_outlined,
        color: SpTone.info.accent(context),
      ),
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          testId(
            'btn_submit_correction',
            FilledButton.icon(
              key: const Key('btn_submit_correction'),
              onPressed: _submitting ? null : _submit,
              icon: const Icon(Icons.send_outlined),
              label: Text(
                _submitting ? 'Gönderiliyor...' : 'Düzeltme Talebi Gönder',
              ),
            ),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        autovalidateMode: _submitAttempted
            ? AutovalidateMode.always
            : AutovalidateMode.disabled,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            testId(
              'btn_pick_correction_due',
              OutlinedButton.icon(
                key: const Key('btn_pick_correction_due'),
                onPressed: _loadingPicker || _submitting ? null : _pickUnitAndDue,
                icon: const Icon(Icons.search_outlined),
                label: Text(
                  _loadingPicker
                      ? 'Daire borçları yükleniyor...'
                      : 'Daire ve Borç Seç',
                ),
              ),
            ),
            if (_selectedDueSummary != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                _selectedDueSummary!,
                style: textTheme.bodySmall?.copyWith(
                  color: SpTone.info.foreground(context),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            // The debt is identified by what the picker shows, never by an id.
            FormField<String>(
              validator: (_) =>
                  _dueIdCtrl.text.isEmpty ? 'Daire ve borç seçin.' : null,
              builder: (field) => field.hasError && _dueIdCtrl.text.isEmpty
                  ? Text(
                      field.errorText ?? '',
                      style: textTheme.bodySmall?.copyWith(
                        color: SpTone.danger.foreground(context),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: AppSpacing.md),
            buttonSemantics(
              child: testId(
                'correction_kind_picker',
                InkWell(
                  key: const Key('correction_kind_picker'),
                  onTap: _submitting ? null : _pickKind,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Düzeltme Türü',
                      suffixIcon: Icon(Icons.arrow_drop_down),
                    ),
                    child: Text(_kind.labelTr),
                  ),
                ),
              ),
            ),
            correctionKindHint(_kind),
            if (_kind.requiresScalarAmount) ...[
              const SizedBox(height: AppSpacing.md),
              KeyedSubtree(
                key: ValueKey(_kind),
                child: testId(
                  'correction_amount_field',
                  SpMoneyFormField(
                    key: const Key('correction_amount_field'),
                    controller: _amountCtrl,
                    enabled: !_submitting,
                    // The limit is shown as soon as the amount passes it.
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    onAmountChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: _kind == AccrualCorrectionKind.creditNote
                          ? 'Alacak Dekontu Tutarı (₺)'
                          : 'Yeni Anapara Tutarı (₺)',
                    ),
                    extraValidator: (amt) {
                      if (_kind == AccrualCorrectionKind.creditNote &&
                          _maxOriginalPrincipal != null &&
                          amt >= _maxOriginalPrincipal!) {
                        return 'Alacak dekontu orijinal anaparadan (${formatTry(_maxOriginalPrincipal!)}) düşük olmalıdır.';
                      }
                      return null;
                    },
                  ),
                ),
              ),
            ],
            if (_kind == AccrualCorrectionKind.reissue) ...[
              const SizedBox(height: AppSpacing.md),
              buttonSemantics(
                child: testId(
                  'correction_new_debtor_picker',
                  InkWell(
                    key: const Key('correction_new_debtor_picker'),
                    onTap: _submitting ? null : _pickNewDebtorType,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Yeni Borçlu Rolü (isteğe bağlı)',
                        suffixIcon: Icon(Icons.arrow_drop_down),
                      ),
                      child: Text(switch (_newDebtorType) {
                        'OWNER' => 'Kat Maliki',
                        'TENANT' => 'Kiracı',
                        _ => 'Değiştirme (mevcut rol korunsun)',
                      }),
                    ),
                  ),
                ),
              ),
            ],
            if (_kind == AccrualCorrectionKind.reissue ||
                _kind.usesReplacementShares) ...[
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: buttonSemantics(
                      child: testId(
                        'correction_due_date_picker',
                        InkWell(
                          key: const Key('correction_due_date_picker'),
                          onTap: _submitting ? null : _pickCommonDueDate,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Yeni Vade Tarihi (isteğe bağlı)',
                              suffixIcon: Icon(Icons.calendar_today, size: 18),
                            ),
                            child: Text(
                              _dueDate == null
                                  ? 'Mevcut vade korunsun'
                                  : dayFmt.format(_dueDate!),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_dueDate != null)
                    TextButton(
                      onPressed: () => setState(() => _dueDate = null),
                      child: const Text('Temizle'),
                    ),
                ],
              ),
            ],
            if (_kind.usesReplacementShares) ...[
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Yeni Sorumluluk Payları',
                      style: textTheme.titleSmall,
                    ),
                  ),
                  if (sharesSum != null)
                    Text(
                      'Toplam: ${formatTry(sharesSum)}',
                      style: textTheme.labelMedium,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              for (var i = 0; i < _shares.length; i++)
                _buildShareCard(context, i, _shares[i], dayFmt),
              Align(
                alignment: Alignment.centerLeft,
                child: testId(
                  'btn_add_replacement_share',
                  OutlinedButton.icon(
                    key: const Key('btn_add_replacement_share'),
                    onPressed: _submitting
                        ? null
                        : () => setState(() => _shares.add(_ShareDraft())),
                    icon: const Icon(Icons.add),
                    label: const Text('Pay Ekle'),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            testId(
              'correction_reason_field',
              TextFormField(
                key: const Key('correction_reason_field'),
                controller: _reasonCtrl,
                enabled: !_submitting,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Gerekçe',
                  hintText: 'Düzeltme nedenini en az 5 karakterle açıklayın',
                ),
                validator: (v) {
                  final trimmed = v?.trim() ?? '';
                  if (trimmed.length < 5) {
                    return 'Gerekçe en az 5 karakter olmalıdır.';
                  }
                  return null;
                },
              ),
            ),
            if (correctionImpactText(
              kind: _kind,
              before: _selectedOutstanding,
              entered: MoneyInput.parse(_amountCtrl.text).amount,
              sharesTotal: _sharesTotal,
              creditLimit: _maxOriginalPrincipal,
              paid: _selectedPaid,
              paidPenalty: _selectedPaidPenalty,
              lateFee: _selectedLateFee,
            )
                case final impact?) ...[
              const SizedBox(height: AppSpacing.md),
              testId(
                'correction_impact_preview',
                SpGuidanceCard(
                  key: const Key('correction_impact_preview'),
                  icon: Icons.compare_arrows_outlined,
                  title: 'Etki Önizlemesi',
                  message: impact,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            const SpGuidanceCard(
              icon: Icons.rule_outlined,
              title: 'Muhasebe Kuralı',
              message:
                  'Orijinal borç kaydı hiçbir zaman silinmez. Onaylandığında fazla ödenmiş '
                  'tutar borçlunun avans bakiyesine aktarılır ve ters kayıtlar deftere işlenir.',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShareCard(
    BuildContext context,
    int index,
    _ShareDraft draft,
    DateFormat dayFmt,
  ) {
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Pay #${index + 1}',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                if (_shares.length > _minShares)
                  testId(
                    'correction_share_remove_$index',
                    IconButton(
                      key: Key('correction_share_remove_$index'),
                      tooltip: 'Payı kaldır',
                      onPressed: _submitting
                          ? null
                          : () {
                              setState(() {
                                _shares.removeAt(index).dispose();
                              });
                            },
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                testId(
                  'correction_share_debtor_$index',
                  OutlinedButton.icon(
                    key: Key('correction_share_debtor_$index'),
                    onPressed: _submitting ? null : () => _pickShareDebtor(draft),
                    icon: const Icon(Icons.person_outline, size: 18),
                    label: Text(
                      draft.debtorType == 'TENANT' ? 'Kiracı' : 'Kat Maliki',
                    ),
                  ),
                ),
                if (widget.personRepository != null)
                  testId(
                    'correction_share_person_$index',
                    OutlinedButton.icon(
                      key: Key('correction_share_person_$index'),
                      onPressed: _submitting
                          ? null
                          : () => _pickSharePerson(draft),
                      icon: const Icon(Icons.badge_outlined, size: 18),
                      label: Text(draft.personLabel ?? 'Kişi seç (isteğe bağlı)'),
                    ),
                  ),
                testId(
                  'correction_share_due_date_$index',
                  OutlinedButton.icon(
                    key: Key('correction_share_due_date_$index'),
                    onPressed: _submitting
                        ? null
                        : () => _pickShareDueDate(draft),
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(
                      draft.dueDate == null
                          ? 'Pay vadesi'
                          : dayFmt.format(draft.dueDate!),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            testId(
              'correction_share_amount_$index',
              SpMoneyFormField(
                key: Key('correction_share_amount_$index'),
                controller: draft.amountCtrl,
                enabled: !_submitting,
                decoration: const InputDecoration(labelText: 'Pay Tutarı (₺)'),
                onAmountChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
