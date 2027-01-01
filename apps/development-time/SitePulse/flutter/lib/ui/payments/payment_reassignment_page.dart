import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payment_reassignment_models.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_correction_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

import '../../l10n/app_strings.dart';
import '../../repository_registry.dart';
import '../../testing/test_id.dart';
import '../components/app_fullscreen_page.dart';
import '../components/sp_dialog_pages.dart';
import '../components/step_up_prompt.dart';
import '../design_system/sp_feedback.dart';
import '../components/audit_labels.dart';
import '../components/tr_formats.dart';

/// Request a full receipt reassignment. The ledger changes only on approval.
class PaymentReassignmentRequestPage extends StatefulWidget {
  final PaymentReceiptDto receipt;
  final PaymentsPhase3Repository? repository;
  final ResidentsRepository? residents;
  final AccrualCorrectionRepository? statements;
  final Future<bool> Function(BuildContext)? verifyStepUp;

  const PaymentReassignmentRequestPage({
    super.key,
    required this.receipt,
    this.repository,
    this.residents,
    this.statements,
    this.verifyStepUp,
  });

  static Future<bool?> open(BuildContext context, PaymentReceiptDto receipt) =>
      AppFullscreenPage.push<bool>(
        context: context,
        builder: (_) => PaymentReassignmentRequestPage(receipt: receipt),
      );

  @override
  State<PaymentReassignmentRequestPage> createState() =>
      _PaymentReassignmentRequestPageState();
}

class _PaymentReassignmentRequestPageState
    extends State<PaymentReassignmentRequestPage> {
  final _name = TextEditingController();
  final _reason = TextEditingController();
  late Future<List<HomeOwnerItem>> _units;
  HomeOwnerItem? _target;
  String? _role;
  bool _roleChosen = false;

  /// Open debt of the target flat by debtor; null while unknown (#2080).
  Map<String, Decimal>? _openDebt;

  /// Counts target picks, so a slow debt read cannot overwrite a newer one.
  int _targetPick = 0;

  /// Submitting waits for the debt, which can change the default debtor.
  bool _debtLoading = false;
  bool _busy = false;
  String? _error;
  PaymentReassignmentPreview? _preview;
  String? _previewError;
  bool _previewLoading = false;
  int _previewVersion = 0;

  bool get _validPreviewInput =>
      _target != null && _role != null && _name.text.trim().isNotEmpty;

  PaymentsPhase3Repository get _repo =>
      widget.repository ?? RepositoryRegistry.paymentsPhase3();

  Future<List<HomeOwnerItem>> _loadUnits() =>
      (widget.residents ?? RepositoryRegistry.residents()).homeOwners(
        widget.receipt.siteId,
      );

  @override
  void initState() {
    super.initState();
    _units = _loadUnits();
    _name.addListener(_inputChanged);
    _reason.addListener(_inputChanged);
  }

  @override
  void dispose() {
    _name.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _inputChanged() {
    if (!mounted) return;
    setState(_invalidatePreview);
  }

  void _invalidatePreview() {
    _previewVersion++;
    _preview = null;
    _previewError = null;
    _previewLoading = false;
  }

  Future<void> _loadPreview() async {
    if (!_validPreviewInput || _debtLoading || _busy || _previewLoading) return;
    final version = ++_previewVersion;
    setState(() {
      _preview = null;
      _previewError = null;
      _previewLoading = true;
    });
    try {
      final repository = _repo;
      if (repository is! PaymentReassignmentPreviewRepository) {
        throw StateError('Reassignment preview is unavailable');
      }
      final targetUnitId = _target!.unitId;
      final targetRole = _role!;
      final payerName = _name.text.trim();
      final typedReason = _reason.text.trim();
      final reason = typedReason.isEmpty ? 'Dağılım önizlemesi' : typedReason;
      Future<PaymentReassignmentPreview> request() =>
          (repository as PaymentReassignmentPreviewRepository)
              .previewPaymentReassignment(
                siteId: widget.receipt.siteId,
                receipt: widget.receipt.receiptNumber,
                targetUnitId: targetUnitId,
                targetPayerRole: targetRole,
                targetPayerName: payerName,
                reason: reason,
              );
      PaymentReassignmentPreview preview;
      try {
        preview = await request();
      } on ApiException catch (error) {
        if (error.code != 'STEP_UP_REQUIRED' ||
            !mounted ||
            version != _previewVersion) {
          rethrow;
        }
        final verified = widget.verifyStepUp != null
            ? await widget.verifyStepUp!(context)
            : await showStepUpPrompt(
                context,
                reason: 'Bu ödeme aktarımı için şifrenizi doğrulayın.',
              );
        if (!verified || !mounted || version != _previewVersion) return;
        preview = await request();
      }
      if (!mounted || version != _previewVersion) return;
      setState(() => _preview = preview);
    } catch (error) {
      if (!mounted || version != _previewVersion) return;
      setState(() => _previewError = AppStrings.userErrorMessage(error));
    } finally {
      if (mounted && version == _previewVersion) {
        setState(() => _previewLoading = false);
      }
    }
  }

  void _setName() {
    _name.text = switch (_role) {
      'OWNER' => _target?.ownerFullName ?? '',
      'TENANT' => _target?.tenantFullName ?? '',
      _ => '',
    };
  }

  Future<Map<String, Decimal>?> _openDebtOf(HomeOwnerItem unit) async {
    try {
      final statement =
          await (widget.statements ?? RepositoryRegistry.accrualCorrections())
              .unitStatement(unit.unitId);
      final debt = <String, Decimal>{};
      for (final debtor in statement.debtors.where((d) => !d.isFormer)) {
        debt[debtor.debtorType] =
            (debt[debtor.debtorType] ?? Decimal.zero) + debtor.totalOutstanding;
      }
      return debt;
    } catch (error, stackTrace) {
      // The request stays possible; only the debt-based default is lost.
      AppLogger.warn(
        'Could not load the target flat debt for reassignment',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  String? _defaultRole(HomeOwnerItem unit) {
    final debtors = [
      for (final role in const ['OWNER', 'TENANT'])
        if (_hasRole(unit, role) &&
            (_openDebt?[role] ?? Decimal.zero) > Decimal.zero)
          role,
    ];
    if (debtors.length == 1) return debtors.single;
    final hasOwner = unit.ownerFullName.trim().isNotEmpty;
    final hasTenant = unit.tenantFullName?.trim().isNotEmpty ?? false;
    final sourceRole = widget.receipt.payerRole;
    if (sourceRole == 'OWNER' && hasOwner) return 'OWNER';
    if (sourceRole == 'TENANT' && hasTenant) return 'TENANT';
    if (hasOwner && !hasTenant) return 'OWNER';
    if (hasTenant && !hasOwner) return 'TENANT';
    return null;
  }

  bool _hasRole(HomeOwnerItem unit, String? role) => switch (role) {
    'OWNER' => unit.ownerFullName.trim().isNotEmpty,
    'TENANT' => unit.tenantFullName?.trim().isNotEmpty ?? false,
    _ => false,
  };

  Future<void> _choose(List<HomeOwnerItem> units) async {
    final selected = await showSpSelection<HomeOwnerItem>(
      context: context,
      title: 'Hedef daire',
      options: units.where((u) => u.unitId != widget.receipt.unitId).toList(),
      labelOf: (u) => unitLabel(u.block, u.unitNo),
      idOf: (u) => 'reassignment_unit_${u.unitId}',
      selected: _target,
      searchable: true,
    );
    if (!mounted || selected == null) return;
    final pick = ++_targetPick;
    setState(() {
      _invalidatePreview();
      _openDebt = null;
      _debtLoading = true;
      _target = selected;
      if (_roleChosen && !_hasRole(selected, _role)) _roleChosen = false;
      if (!_roleChosen) _role = _defaultRole(selected);
      _setName();
      _error = null;
    });
    final openDebt = await _openDebtOf(selected);
    if (!mounted || pick != _targetPick) return;
    setState(() {
      _openDebt = openDebt;
      _debtLoading = false;
      final role = _roleChosen ? _role : _defaultRole(selected);
      // A typed payer name survives unless the debtor changes.
      if (role != _role) {
        _role = role;
        _setName();
      }
    });
  }

  Future<void> _submit() async {
    if (_target == null ||
        _role == null ||
        _name.text.trim().isEmpty ||
        _reason.text.trim().length < 3) {
      setState(
        () => _error = 'Hedef daireyi, ödeyen kişiyi ve en az 3 karakterlik gerekçeyi girin.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      Future<void> request() async {
        await _repo.requestPaymentReassignment(
          siteId: widget.receipt.siteId,
          receipt: widget.receipt.receiptNumber,
          targetUnitId: _target!.unitId,
          targetPayerRole: _role!,
          targetPayerName: _name.text.trim(),
          reason: _reason.text.trim(),
        );
      }

      try {
        await request();
      } on ApiException catch (error) {
        if (error.code != 'STEP_UP_REQUIRED' || !mounted) rethrow;
        final verified = widget.verifyStepUp != null
            ? await widget.verifyStepUp!(context)
            : await showStepUpPrompt(
                context,
                reason: 'Bu ödeme aktarımı için şifrenizi doğrulayın.',
              );
        if (!verified || !mounted) return;
        await request();
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Ödeme aktarımı talebi',
    subtitle: widget.receipt.receiptNumber,
    bottomBar: AppFullscreenPage.buildBottomBar(
      context: context,
      children: [
        OutlinedButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        testId(
          'reassignment_request_submit',
          ElevatedButton(
            key: const Key('reassignment_request_submit'),
            onPressed: _busy || _debtLoading ? null : _submit,
            child: const Text('Onaya gönder'),
          ),
        ),
      ],
    ),
    child: FutureBuilder<List<HomeOwnerItem>>(
      future: _units,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return SpGuidanceCard(
            icon: Icons.error_outline,
            title: 'Daireler yüklenemedi',
            message: AppStrings.userErrorMessage(snapshot.error),
            tone: SpTone.danger,
            action: OutlinedButton(
              onPressed: () => setState(() => _units = _loadUnits()),
              child: const Text('Yeniden dene'),
            ),
          );
        }
        final units = snapshot.data ?? const <HomeOwnerItem>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Kaynak daire: ${widget.receipt.unitLabel ?? widget.receipt.unitId}',
            ),
            Text('Tutar: ${formatTry(widget.receipt.totalAmount)}'),
            const Text(
              'Onay sonrası kaynak makbuz ters kaydedilir ve hedef daireye yeni ödeme işlenir.',
            ),
            const SizedBox(height: 16),
            testId(
              'reassignment_target_unit',
              OutlinedButton(
                key: const Key('reassignment_target_unit'),
                onPressed: _busy ? null : () => _choose(units),
                child: Text(
                  _target == null
                      ? 'Hedef daireyi seç'
                      : unitLabel(_target!.block, _target!.unitNo),
                ),
              ),
            ),
            const SizedBox(height: 12),
            testId(
              'reassignment_target_role',
              OutlinedButton(
                key: const Key('reassignment_target_role'),
                onPressed: _busy
                    ? null
                    : () async {
                        final role = await showSpSelection<String>(
                          context: context,
                          title: 'Hedef borçlu',
                          options: const ['OWNER', 'TENANT'],
                          labelOf: (r) =>
                              r == 'OWNER' ? 'Kat Maliki' : 'Kiracı',
                          selected: _role,
                        );
                        if (!mounted || role == null) return;
                        setState(() {
                          _invalidatePreview();
                          _role = role;
                          _roleChosen = true;
                          _setName();
                        });
                      },
                child: Text(switch (_role) {
                  'OWNER' => 'Kat Maliki',
                  'TENANT' => 'Kiracı',
                  _ => 'Hedef borçluyu seç',
                }),
              ),
            ),
            const SizedBox(height: 12),
            if (_debtLoading) const LinearProgressIndicator(),
            if (_openDebt != null && _role != null)
              testId(
                'reassignment_target_debt',
                Text(
                  (_openDebt![_role] ?? Decimal.zero) > Decimal.zero
                      ? 'Hedef borçlunun açık borcu: ${formatTry(_openDebt![_role]!)}'
                      : 'Hedef borçlunun açık borcu yok; tutar avansa aktarılır.',
                  key: const Key('reassignment_target_debt'),
                ),
              ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Hedef ödeyen adı'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _reason,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Aktarım gerekçesi'),
            ),
            const SizedBox(height: 12),
            testId(
              'reassignment_preview_load',
              OutlinedButton.icon(
                key: const Key('reassignment_preview_load'),
                onPressed:
                    !_validPreviewInput || _busy || _debtLoading || _previewLoading
                    ? null
                    : _loadPreview,
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Dağılımı önizle'),
              ),
            ),
            if (_previewLoading) const LinearProgressIndicator(),
            if (_previewError != null)
              Text(
                'Önizleme alınamadı: $_previewError',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (_preview != null) _ReassignmentPreviewView(preview: _preview!),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        );
      },
    ),
  );
}

/// The server calculates this allocation without posting a ledger entry.
class _ReassignmentPreviewView extends StatelessWidget {
  final PaymentReassignmentPreview preview;

  const _ReassignmentPreviewView({required this.preview});

  @override
  Widget build(BuildContext context) {
    final applied = preview.items.where((item) => item.applied > Decimal.zero);
    return testId(
      'reassignment_preview_result',
      Column(
        key: const Key('reassignment_preview_result'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          Text(
            'Tahmini dağılım',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const Text(
            'Bu önizleme bilgilendirme amaçlıdır. Dağılım onaydan önce değişebilir.',
          ),
          if (applied.isEmpty) const Text('Borçlara uygulanacak tutar yok.'),
          for (final item in applied)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${trMonthLabel(item.period)} · ${expenseTypeLabel(item.expenseType)}',
              ),
              subtitle: Text(
                '${debtorLabel(item.debtorType)}\n'
                'Ana para: ${formatTry(item.appliedPrincipal)} · '
                'Gecikme: ${formatTry(item.appliedPenalty)}\n'
                'Kalan: ${formatTry(item.remaining)}',
              ),
              trailing: Text(formatTry(item.applied)),
            ),
          Text('Avans: ${formatTry(preview.advance)}'),
          if (preview.excess > Decimal.zero)
            Text('Fazla tutar: ${formatTry(preview.excess)}'),
        ],
      ),
    );
  }
}

/// Per-period distribution lines of a reassignment preview; shared by the
/// approval card and its confirmation dialog.
List<String> reassignmentPreviewLines(PaymentReassignmentPreview preview) {
  final applied = preview.items.where((item) => item.applied > Decimal.zero);
  return [
    for (final item in applied)
      '${trMonthLabel(item.period)} (${expenseTypeLabel(item.expenseType)}): '
          '${formatTry(item.applied)} '
          '(anapara ${formatTry(item.appliedPrincipal)}, gecikme ${formatTry(item.appliedPenalty)})'
          ' · kalan ${formatTry(item.remaining)}',
    if (preview.advance > Decimal.zero) 'Avans: ${formatTry(preview.advance)}',
    if (preview.excess > Decimal.zero)
      'Fazla tutar: ${formatTry(preview.excess)}',
  ];
}

/// Site managers review pending reassignment requests here.
class PaymentReassignmentQueuePage extends StatefulWidget {
  final PaymentsPhase3Repository? repository;
  final ResidentsRepository? residents;
  final Future<bool> Function(BuildContext)? verifyStepUp;
  const PaymentReassignmentQueuePage({
    super.key,
    this.repository,
    this.residents,
    this.verifyStepUp,
  });

  static Future<void> open(BuildContext context) =>
      AppFullscreenPage.push<void>(
        context: context,
        builder: (_) => const PaymentReassignmentQueuePage(),
      );

  @override
  State<PaymentReassignmentQueuePage> createState() =>
      _PaymentReassignmentQueuePageState();
}

class _PaymentReassignmentQueuePageState
    extends State<PaymentReassignmentQueuePage> {
  PaymentsPhase3Repository get _repo =>
      widget.repository ?? RepositoryRegistry.paymentsPhase3();
  late Future<List<PaymentReassignment>> _items;
  bool _busy = false;

  /// `siteId/unitId` to the flat label the approver recognises.
  final _unitLabels = <String, String>{};

  /// Indicative per-period distribution by request id; absent when unavailable.
  final _previews = <String, PaymentReassignmentPreview>{};

  @override
  void initState() {
    super.initState();
    _items = _load();
  }

  void _reload() => setState(() => _items = _load());

  Future<List<PaymentReassignment>> _load() async {
    final items = await _repo.paymentReassignments();
    for (final siteId in {for (final item in items) item.siteId}) {
      try {
        final residents = widget.residents ?? RepositoryRegistry.residents();
        for (final unit in await residents.homeOwners(siteId)) {
          _unitLabels['$siteId/${unit.unitId}'] = unitLabel(
            unit.block,
            unit.unitNo,
          );
        }
      } catch (error, stackTrace) {
        // The queue stays usable; flats fall back to their ids.
        AppLogger.warn(
          'Could not load flat labels for reassignment queue',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    _previews.clear();
    if (_repo case final PaymentReassignmentPreviewRepository previews) {
      for (final item in items.where((item) => item.status == 'PENDING')) {
        try {
          _previews[item.id] = await previews.previewPaymentReassignment(
            siteId: item.siteId,
            receipt: item.originalReceiptNumber,
            targetUnitId: item.targetUnitId,
            targetPayerRole: item.targetPayerRole,
            targetPayerName: item.targetPayerName ?? '',
            reason: item.reason,
          );
        } catch (error) {
          // The distribution is informative; approval still works without it.
          AppLogger.warn(
            'Reassignment preview unavailable for ${item.id}',
            error: error,
          );
        }
      }
    }
    return items;
  }

  String _unitLabel(String siteId, String unitId) =>
      _unitLabels['$siteId/$unitId'] ?? 'Daire $unitId';

  Future<void> _decide(PaymentReassignment item, bool approve) async {
    final preview = _previews[item.id];
    final lines = preview == null
        ? const <String>[]
        : reassignmentPreviewLines(preview);
    final distribution = lines.isEmpty
        ? ''
        : '\n\nDağılım:\n${lines.join('\n')}';
    final confirmed = await AppFullscreenPage.pushConfirmation(
      context: context,
      title: approve ? 'Ödeme aktarımını onayla' : 'Ödeme aktarımını reddet',
      message: approve
          ? '${item.originalReceiptNumber} ters kaydedilecek ve ${formatTry(item.amount)} hedef daireye (${_unitLabel(item.siteId, item.targetUnitId)}) işlenecek.$distribution'
          : '${item.originalReceiptNumber} için aktarım talebi reddedilecek.',
      confirmLabel: approve ? 'Onayla' : 'Reddet',
    );
    if (!mounted || confirmed != true) return;
    setState(() => _busy = true);
    Future<void> decide() => _repo.decidePaymentReassignment(
      item.id,
      siteId: item.siteId,
      approve: approve,
    );
    try {
      try {
        await decide();
      } on ApiException catch (error) {
        if (error.code != 'STEP_UP_REQUIRED' || !mounted) rethrow;
        final verified = widget.verifyStepUp != null
            ? await widget.verifyStepUp!(context)
            : await showStepUpPrompt(
                context,
                reason: 'Bu ödeme aktarımı için şifrenizi doğrulayın.',
              );
        if (!verified || !mounted) return;
        await decide();
      }
      if (!mounted) return;
      SpToast.success(
        context,
        approve ? 'Aktarım onaylandı.' : 'Talep reddedildi.',
      );
      _reload();
    } catch (error) {
      if (mounted) SpToast.error(context, AppStrings.userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppFullscreenPage(
    title: 'Ödeme aktarım talepleri',
    subtitle: 'Dört göz onayı',
    isScrollable: false,
    actions: [
      IconButton(
        onPressed: _busy ? null : _reload,
        tooltip: 'Yenile',
        icon: const Icon(Icons.refresh),
      ),
    ],
    child: FutureBuilder<List<PaymentReassignment>>(
      future: _items,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return SpGuidanceCard(
            icon: Icons.error_outline,
            title: 'Talepler yüklenemedi',
            message: AppStrings.userErrorMessage(snapshot.error),
            tone: SpTone.danger,
            action: OutlinedButton(
              onPressed: _reload,
              child: const Text('Yeniden dene'),
            ),
          );
        }
        final pending = (snapshot.data ?? const <PaymentReassignment>[])
            .where((item) => item.status == 'PENDING')
            .toList();
        if (pending.isEmpty) {
          return const SpGuidanceCard(
            icon: Icons.check_circle_outline,
            title: 'Bekleyen ödeme aktarımı yok',
            message: 'Yeni aktarım talepleri burada görünür.',
          );
        }
        return ListView(
          children: [
            for (final item in pending)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${item.originalReceiptNumber} · ${formatTry(item.amount)}',
                      ),
                      Text(
                        '${_unitLabel(item.siteId, item.originalUnitId)} → ${_unitLabel(item.siteId, item.targetUnitId)}',
                      ),
                      Text(
                        '${item.targetPayerRole == 'TENANT' ? 'Kiracı' : 'Kat Maliki'} · ${item.targetPayerName ?? ''}',
                      ),
                      Text('Gerekçe: ${item.reason}'),
                      if (_previews[item.id] case final preview?) ...[
                        const SizedBox(height: 8),
                        testId(
                          'reassignment_preview_${item.id}',
                          Text(
                            key: Key('reassignment_preview_${item.id}'),
                            'Dağılım:\n${reassignmentPreviewLines(preview).join('\n')}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                      Text('Talep eden: ${accessActorLabel(item.requestedBy)}'),
                      if (!item.callerCanApprove)
                        const Text(
                          'Bu talebi başka bir yönetici veya yetkili muhasebeci onaylamalıdır.',
                        ),
                      Wrap(
                        children: [
                          if (item.callerCanApprove)
                            testId(
                              'reassignment_approve_${item.id}',
                              TextButton(
                                key: Key('reassignment_approve_${item.id}'),
                                onPressed: _busy
                                    ? null
                                    : () => _decide(item, true),
                                child: const Text('Onayla'),
                              ),
                            ),
                          testId(
                            'reassignment_reject_${item.id}',
                            TextButton(
                              key: Key('reassignment_reject_${item.id}'),
                              onPressed: _busy
                                  ? null
                                  : () => _decide(item, false),
                              child: const Text('Reddet'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
