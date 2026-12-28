import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';
import 'package:sitepulse_domain/domain/models/capital_project_commands.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/capital_projects_repository.dart';
import 'package:sitepulse_data/logging/app_logger.dart';

class ResidentCapitalProjectDetails {
  final CapitalProjectItem project;
  final List<CapitalProjectInstallmentItem> installments;

  const ResidentCapitalProjectDetails({
    required this.project,
    required this.installments,
  });
}

/// Capital project state and actions, isolated from the dashboard shell.
class CapitalProjectsController extends ChangeNotifier {
  final CapitalProjectsRepository _repository;
  final bool isTestMode;
  final String? Function() _siteIdProvider;

  CapitalProjectsController({
    required CapitalProjectsRepository repository,
    required this.isTestMode,
    String? Function()? siteIdProvider,
  }) : _repository = repository,
       _siteIdProvider = siteIdProvider ?? _emptySiteId;

  static String? _emptySiteId() => null;

  List<CapitalProjectItem> _residentCapitalProjects = [];
  List<CapitalProjectItem> get residentCapitalProjects =>
      List.unmodifiable(_residentCapitalProjects);

  List<CapitalProjectItem> _capitalProjects = [];
  List<CapitalProjectItem> get capitalProjects => _capitalProjects;

  CapitalProjectItem? _activeCapitalProject;
  CapitalProjectItem? get activeCapitalProject => _activeCapitalProject;

  List<CapitalProjectInstallmentItem> _capitalInstallments = [];
  List<CapitalProjectInstallmentItem> get capitalInstallments =>
      _capitalInstallments;

  List<CapitalContractorDisbursementItem> _capitalDisbursements = [];
  List<CapitalContractorDisbursementItem> get capitalDisbursements =>
      _capitalDisbursements;

  List<UnitCapitalShareItem> _unitCapitalShares = [];
  List<UnitCapitalShareItem> get unitCapitalShares => _unitCapitalShares;

  bool _isLoadingCapitalProjects = false;
  bool get isLoadingCapitalProjects => _isLoadingCapitalProjects;

  String? _capitalProjectError;
  String? get capitalProjectError => _capitalProjectError;

  void clear() {
    _residentCapitalProjects = [];
    _capitalProjects = [];
    _activeCapitalProject = null;
    _capitalInstallments = [];
    _capitalDisbursements = [];
    _unitCapitalShares = [];
    _isLoadingCapitalProjects = false;
    _capitalProjectError = null;
    notifyListeners();
  }

  void setCapitalProjectsForTesting(List<CapitalProjectItem> projects) {
    _capitalProjects = List.from(projects);
    _activeCapitalProject = _capitalProjects.firstOrNull;
    notifyListeners();
  }

  Future<List<CapitalProjectItem>> fetchResidentCapitalProjects(
    String siteId,
  ) async {
    if (siteId.isEmpty) return const [];
    if (isTestMode) {
      _residentCapitalProjects = _getTestFixtureCapitalProjects()
          .where((project) => project.status == 'ACTIVE')
          .toList();
      notifyListeners();
      return _residentCapitalProjects;
    }

    try {
      _residentCapitalProjects = (await _repository.projects(siteId: siteId))
          .where((project) => project.status == 'ACTIVE')
          .toList();
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Resident capital project list request failed before receiving a response',
        tag: 'CapitalProjects',
        error: error,
        stackTrace: stackTrace,
      );
      _residentCapitalProjects = [];
    }
    notifyListeners();
    return _residentCapitalProjects;
  }

  Future<ResidentCapitalProjectDetails?> fetchResidentCapitalProjectDetails(
    String projectId,
  ) async {
    if (isTestMode) {
      final project = _getTestFixtureCapitalProjects()
          .where((item) => item.id == projectId)
          .firstOrNull;
      if (project == null) return null;
      return ResidentCapitalProjectDetails(
        project: project,
        installments: _getTestFixtureCapitalInstallments(project.id),
      );
    }

    try {
      final project = await _repository.project(projectId);
      final installments = await _repository.installments(projectId);
      return ResidentCapitalProjectDetails(
        project: project,
        installments: installments,
      );
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Resident capital project details request failed',
        tag: 'CapitalProjects',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// A reload keeps the project on screen; the first one only when it is gone.
  CapitalProjectItem _keptSelection() => _capitalProjects.firstWhere(
    (project) => project.id == _activeCapitalProject?.id,
    orElse: () => _capitalProjects.first,
  );

  Future<List<CapitalProjectItem>> fetchCapitalProjects({
    String? siteId,
  }) async {
    _isLoadingCapitalProjects = true;
    _capitalProjectError = null;
    notifyListeners();

    final effectiveSiteId = siteId ?? _siteIdProvider() ?? '';

    if (!isTestMode) {
      try {
        _capitalProjects = await _repository.projects(siteId: effectiveSiteId);
        if (_capitalProjects.isNotEmpty) {
          _activeCapitalProject = _keptSelection();
          await selectCapitalProject(_activeCapitalProject!);
        } else {
          _activeCapitalProject = null;
        }
        _isLoadingCapitalProjects = false;
        notifyListeners();
        return _capitalProjects;
      } catch (e) {
        AppLogger.warn(
          'Capital project list request failed',
          tag: 'CapitalProjects',
          error: e,
        );
      }
    }

    if (!isTestMode) {
      _capitalProjects = [];
      _activeCapitalProject = null;
      _capitalInstallments = [];
      _capitalDisbursements = [];
      _unitCapitalShares = [];
      _isLoadingCapitalProjects = false;
      notifyListeners();
      return _capitalProjects;
    }

    _capitalProjects = _getTestFixtureCapitalProjects();
    if (_capitalProjects.isNotEmpty) {
      _activeCapitalProject = _keptSelection();
      _capitalInstallments = _getTestFixtureCapitalInstallments(
        _activeCapitalProject!.id,
      );
      _unitCapitalShares = _getTestFixtureUnitCapitalShares(
        _activeCapitalProject!.id,
      );
      _capitalDisbursements = _getTestFixtureCapitalDisbursements(
        _activeCapitalProject!.id,
      );
    }
    _isLoadingCapitalProjects = false;
    notifyListeners();
    return _capitalProjects;
  }

  List<CapitalProjectItem> _getTestFixtureCapitalProjects() {
    return [
      CapitalProjectItem(
        id: '1',
        siteId: '1',
        title: 'Asansör Revizyonu ve Yeşil Etiket',
        category: 'ELEVATOR',
        description: 'A ve B Blok 2 adet asansörün TSE standardına uyumlu yeşil etiket revizyonu ve halat değişimi',
        totalBudget: Decimal.parse('120000.00'),
        allocationBasis: 'BY_LAND_SHARE',
        targetStartDate: DateTime(2026, 9, 1),
        targetCompletionDate: DateTime(2026, 12, 1),
        contractorName: 'Schindler & Doğan Asansör Sanayi',
        contractorTaxNo: '3120495811',
        contractorIban: 'TR560006200000012345678901',
        contractAmount: Decimal.parse('120000.00'),
        status: 'ACTIVE',
        collectedAmount: Decimal.parse('60000.00'),
        disbursedAmount: Decimal.parse('40000.00'),
        remainingFundBalance: Decimal.parse('20000.00'),
        totalUnitsCount: 12,
        installmentsCount: 4,
        createdAt: DateTime(2026, 8, 20),
      ),
    ];
  }

  List<CapitalProjectInstallmentItem> _getTestFixtureCapitalInstallments(
    String projectId,
  ) {
    return [
      CapitalProjectInstallmentItem(
        id: '1',
        projectId: projectId,
        installmentNumber: 1,
        totalInstallments: 4,
        dueDate: DateTime(2026, 9, 15),
        installmentBudget: Decimal.parse('30000.00'),
        percentage: Decimal.parse('25.00'),
        isAccrued: true,
        accruedAt: DateTime(2026, 9, 1),
      ),
      CapitalProjectInstallmentItem(
        id: '2',
        projectId: projectId,
        installmentNumber: 2,
        totalInstallments: 4,
        dueDate: DateTime(2026, 10, 15),
        installmentBudget: Decimal.parse('30000.00'),
        percentage: Decimal.parse('25.00'),
        isAccrued: true,
        accruedAt: DateTime(2026, 10, 1),
      ),
      CapitalProjectInstallmentItem(
        id: '3',
        projectId: projectId,
        installmentNumber: 3,
        totalInstallments: 4,
        dueDate: DateTime(2026, 11, 15),
        installmentBudget: Decimal.parse('30000.00'),
        percentage: Decimal.parse('25.00'),
        isAccrued: false,
      ),
      CapitalProjectInstallmentItem(
        id: '4',
        projectId: projectId,
        installmentNumber: 4,
        totalInstallments: 4,
        dueDate: DateTime(2026, 12, 15),
        installmentBudget: Decimal.parse('30000.00'),
        percentage: Decimal.parse('25.00'),
        isAccrued: false,
      ),
    ];
  }

  List<CapitalContractorDisbursementItem> _getTestFixtureCapitalDisbursements(
    String projectId,
  ) {
    return [
      CapitalContractorDisbursementItem(
        id: '1',
        projectId: projectId,
        milestoneName: '1. Hakediş: Halat ve Pano Değişimi',
        invoiceNumber: 'FAT-2026-089',
        amount: Decimal.parse('40000.00'),
        disbursementDate: DateTime(2026, 9, 2),
        recipientName: 'Schindler & Doğan Asansör Sanayi',
        recipientIban: 'TR560006200000012345678901',
        paymentReference: 'REF-HAKEDIS-01',
        disbursementMethod: 'BANK_TRANSFER',
        notes: 'Malzeme temini ve avans ödemesi',
        createdAt: DateTime(2026, 9, 2),
      ),
    ];
  }

  List<UnitCapitalShareItem> _getTestFixtureUnitCapitalShares(
    String projectId,
  ) {
    return [
      UnitCapitalShareItem(
        unitId: '1',
        block: 'A',
        unitNumber: 1,
        ownerName: 'Ali Kaya',
        landShare: 24,
        totalProjectShare: Decimal.parse('10000.00'),
        totalAccrued: Decimal.parse('5000.00'),
        totalPaid: Decimal.parse('5000.00'),
        remainingDebt: Decimal.zero,
        isSettled: true,
      ),
      UnitCapitalShareItem(
        unitId: '2',
        block: 'A',
        unitNumber: 2,
        ownerName: 'Mehmet Demir',
        landShare: 24,
        totalProjectShare: Decimal.parse('10000.00'),
        totalAccrued: Decimal.parse('5000.00'),
        totalPaid: Decimal.parse('2500.00'),
        remainingDebt: Decimal.parse('2500.00'),
        isSettled: false,
      ),
      UnitCapitalShareItem(
        unitId: '3',
        block: 'B',
        unitNumber: 1,
        ownerName: 'Ahmet Yılmaz',
        landShare: 24,
        totalProjectShare: Decimal.parse('10000.00'),
        totalAccrued: Decimal.parse('5000.00'),
        totalPaid: Decimal.zero,
        remainingDebt: Decimal.parse('5000.00'),
        isSettled: false,
      ),
    ];
  }

  Future<void> selectCapitalProject(CapitalProjectItem project) async {
    _activeCapitalProject = project;
    notifyListeners();
    await Future.wait([
      fetchCapitalInstallments(project.id),
      fetchCapitalDisbursements(project.id),
      fetchUnitCapitalShares(project.id),
    ]);
  }

  Future<List<CapitalProjectInstallmentItem>> fetchCapitalInstallments(
    String projectId,
  ) async {
    if (!isTestMode) {
      try {
        _capitalInstallments = await _repository.installments(projectId);
        notifyListeners();
        return _capitalInstallments;
      } catch (e) {
        AppLogger.warn(
          'Capital project installment request failed',
          tag: 'CapitalProjects',
          error: e,
        );
      }
    }

    _capitalInstallments = isTestMode
        ? _getTestFixtureCapitalInstallments(projectId)
        : [];
    notifyListeners();
    return _capitalInstallments;
  }

  Future<List<CapitalContractorDisbursementItem>> fetchCapitalDisbursements(
    String projectId,
  ) async {
    if (!isTestMode) {
      try {
        _capitalDisbursements = await _repository.disbursements(projectId);
        notifyListeners();
        return _capitalDisbursements;
      } catch (e) {
        AppLogger.warn(
          'Capital project disbursement request failed',
          tag: 'CapitalProjects',
          error: e,
        );
      }
    }

    _capitalDisbursements = isTestMode
        ? _getTestFixtureCapitalDisbursements(projectId)
        : [];
    notifyListeners();
    return _capitalDisbursements;
  }

  Future<List<UnitCapitalShareItem>> fetchUnitCapitalShares(
    String projectId,
  ) async {
    if (!isTestMode) {
      try {
        _unitCapitalShares = await _repository.unitShares(projectId);
        notifyListeners();
        return _unitCapitalShares;
      } catch (e) {
        AppLogger.warn(
          'Capital project unit-share request failed',
          tag: 'CapitalProjects',
          error: e,
        );
      }
    }

    _unitCapitalShares = isTestMode
        ? _getTestFixtureUnitCapitalShares(projectId)
        : [];
    notifyListeners();
    return _unitCapitalShares;
  }

  Future<CapitalProjectItem?> createCapitalProject({
    String? siteId,
    required String title,
    String? category,
    String? description,
    required Decimal totalBudget,
    String? allocationBasis,
    DateTime? targetStartDate,
    DateTime? targetCompletionDate,
    String? contractorName,
    String? contractorTaxNo,
    String? contractorIban,
    Decimal? contractAmount,
    List<Map<String, dynamic>>? installments,
  }) async {
    final effectiveSiteId = siteId ?? _siteIdProvider() ?? '';
    if (!isTestMode) {
      try {
        final created = await _repository.createProject(
          CapitalProjectDraft(
            siteId: effectiveSiteId,
            title: title,
            category: category ?? 'ELEVATOR',
            description: description,
            totalBudget: totalBudget,
            allocationBasis: allocationBasis ?? 'BY_LAND_SHARE',
            targetStartDate: targetStartDate ?? DateTime.now(),
            targetCompletionDate: targetCompletionDate,
            contractorName: contractorName,
            contractorTaxNo: contractorTaxNo,
            contractorIban: contractorIban,
            contractAmount: contractAmount,
            installments:
                installments
                    ?.map(
                      (item) => CapitalProjectInstallmentDraft(
                        number: item['installment_number'] as int,
                        total: item['total_installments'] as int,
                        dueDate:
                            DateTime.tryParse(
                              item['due_date']?.toString() ?? '',
                            ) ??
                            DateTime.now(),
                        budget: readDecimal(item, 'installment_budget'),
                        percentage: readDecimal(item, 'percentage'),
                      ),
                    )
                    .toList() ??
                const [],
          ),
        );
        await fetchCapitalProjects(siteId: effectiveSiteId);
        await selectCapitalProject(created);
        return created;
      } catch (e) {
        AppLogger.warn(
          'Capital project creation failed',
          tag: 'CapitalProjects',
          error: e,
        );
      }
      return null;
    }

    int maxProjId = 0;
    for (final p in _capitalProjects) {
      final parsed = int.tryParse(p.id);
      if (parsed != null && parsed > maxProjId) {
        maxProjId = parsed;
      }
    }
    final nextProjId =
        '${maxProjId > 0 ? maxProjId + 1 : _capitalProjects.length + 1}';

    final newProject = CapitalProjectItem(
      id: nextProjId,
      siteId: effectiveSiteId,
      title: title,
      category: category ?? 'ELEVATOR',
      description: description,
      totalBudget: totalBudget,
      allocationBasis: allocationBasis ?? 'BY_LAND_SHARE',
      targetStartDate: targetStartDate ?? DateTime.now(),
      targetCompletionDate: targetCompletionDate,
      contractorName: contractorName,
      contractorTaxNo: contractorTaxNo,
      contractorIban: contractorIban,
      contractAmount: contractAmount,
      status: 'ACTIVE',
      collectedAmount: Decimal.zero,
      disbursedAmount: Decimal.zero,
      remainingFundBalance: Decimal.zero,
      totalUnitsCount: 12,
      installmentsCount: installments?.length ?? 1,
      createdAt: DateTime.now(),
    );
    _capitalProjects.insert(0, newProject);
    _activeCapitalProject = newProject;
    if (installments != null) {
      _capitalInstallments = installments.map((inst) {
        return CapitalProjectInstallmentItem(
          id: '${inst['installment_number']}',
          projectId: newProject.id,
          installmentNumber: inst['installment_number'] as int,
          totalInstallments: inst['total_installments'] as int,
          dueDate:
              DateTime.tryParse(inst['due_date']?.toString() ?? '') ??
              DateTime.now(),
          installmentBudget: readDecimal(inst, 'installment_budget'),
          percentage: readDecimal(inst, 'percentage'),
          isAccrued: false,
        );
      }).toList();
    }
    notifyListeners();
    return newProject;
  }

  /// Saves an edited project. Returns the error message, or null on success.
  Future<String?> updateCapitalProject(
    String projectId,
    CapitalProjectDraft draft,
    String? decisionReference,
  ) => _changeProject(
    projectId,
    () => _repository.updateProject(
      projectId,
      draft,
      decisionReference: decisionReference,
    ),
    'Proje güncellenemedi.',
  );

  /// Cancels a project. Returns the error message, or null on success.
  Future<String?> cancelCapitalProject(String projectId, String reason) =>
      _changeProject(
        projectId,
        () => _repository.cancelProject(projectId, reason),
        'Proje iptal edilemedi.',
      );

  Future<String?> _changeProject(
    String projectId,
    Future<CapitalProjectItem> Function() change,
    String fallback,
  ) async {
    if (isTestMode) return fallback;
    try {
      final project = await change();
      await fetchCapitalProjects(siteId: project.siteId);
      await selectCapitalProject(project);
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (e, stackTrace) {
      AppLogger.warn(
        'Capital project change failed',
        tag: 'CapitalProjects',
        error: e,
        stackTrace: stackTrace,
      );
      return fallback;
    }
  }

  /// CSV bytes of the project audit report, or null when the export failed.
  Future<List<int>?> exportCapitalProjectAudit(String projectId) async {
    if (isTestMode) {
      return utf8.encode(
        'section,reference,description,amount,date,actor,status\n'
        'project,"$projectId","Audit export",0,,,\n',
      );
    }
    try {
      return await _repository.auditExportCsv(projectId);
    } catch (e, stackTrace) {
      AppLogger.warn(
        'Capital project audit export failed',
        tag: 'CapitalProjects',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<Map<String, dynamic>> accrueCapitalInstallment(
    String projectId,
    int installmentNumber,
  ) async {
    if (!isTestMode) {
      try {
        final result = await _repository.accrueInstallment(
          projectId,
          installmentNumber,
        );
        await Future.wait([
          fetchCapitalInstallments(projectId),
          fetchUnitCapitalShares(projectId),
          fetchCapitalProjects(),
        ]);
        return result;
      } catch (e) {
        AppLogger.warn(
          'Capital project installment accrual failed',
          tag: 'CapitalProjects',
          error: e,
        );
      }
    }

    if (!isTestMode) {
      return {
        'success': false,
        'message': 'Bağlantı hatası: Taksit tahakkuk ettirilemedi.',
      };
    }

    // Test mode fallback
    final idx = _capitalInstallments.indexWhere(
      (i) =>
          i.projectId == projectId && i.installmentNumber == installmentNumber,
    );
    if (idx != -1) {
      final old = _capitalInstallments[idx];
      _capitalInstallments[idx] = CapitalProjectInstallmentItem(
        id: old.id,
        projectId: old.projectId,
        installmentNumber: old.installmentNumber,
        totalInstallments: old.totalInstallments,
        dueDate: old.dueDate,
        installmentBudget: old.installmentBudget,
        percentage: old.percentage,
        isAccrued: true,
        accruedAt: DateTime.now(),
      );
      notifyListeners();
    }
    return {
      'success': true,
      'message':
          '$installmentNumber. Taksit tüm kat maliklerine başarıyla tahakkuk ettirildi.',
    };
  }

  /// Rethrows API failures; other failures are logged and return null.
  Future<CapitalContractorDisbursementItem?> recordCapitalDisbursement(
    String projectId, {
    required String milestoneName,
    String? invoiceNumber,
    required Decimal amount,
    DateTime? disbursementDate,
    required String recipientName,
    required String recipientIban,
    String? paymentReference,
    String? disbursementMethod,
    String? notes,
  }) async {
    if (!isTestMode) {
      try {
        final created = await _repository.recordDisbursement(
          projectId,
          CapitalDisbursementDraft(
            milestoneName: milestoneName,
            invoiceNumber: invoiceNumber,
            amount: amount,
            disbursementDate: disbursementDate ?? DateTime.now(),
            recipientName: recipientName,
            recipientIban: recipientIban,
            paymentReference: paymentReference,
            disbursementMethod: disbursementMethod ?? 'BANK_TRANSFER',
            notes: notes,
          ),
        );
        await Future.wait([
          fetchCapitalDisbursements(projectId),
          fetchCapitalProjects(),
        ]);
        return created;
      } on ApiException catch (e) {
        AppLogger.warn(
          'Capital project disbursement failed',
          tag: 'CapitalProjects',
          error: e,
        );
        rethrow;
      } catch (e) {
        AppLogger.warn(
          'Capital project disbursement failed',
          tag: 'CapitalProjects',
          error: e,
        );
      }
      return null;
    }

    int maxDisbId = 0;
    for (final d in _capitalDisbursements) {
      final parsed = int.tryParse(d.id);
      if (parsed != null && parsed > maxDisbId) {
        maxDisbId = parsed;
      }
    }
    final nextDisbId =
        '${maxDisbId > 0 ? maxDisbId + 1 : _capitalDisbursements.length + 1}';

    final newDisbursement = CapitalContractorDisbursementItem(
      id: nextDisbId,
      projectId: projectId,
      milestoneName: milestoneName,
      invoiceNumber: invoiceNumber,
      amount: amount,
      disbursementDate: disbursementDate ?? DateTime.now(),
      recipientName: recipientName,
      recipientIban: recipientIban,
      paymentReference: paymentReference,
      disbursementMethod: disbursementMethod ?? 'BANK_TRANSFER',
      notes: notes,
      createdAt: DateTime.now(),
    );
    _capitalDisbursements.insert(0, newDisbursement);
    if (_activeCapitalProject != null &&
        _activeCapitalProject!.id == projectId) {
      final old = _activeCapitalProject!;
      final newDisbursed = old.disbursedAmount + amount;
      final newRemaining = old.collectedAmount - newDisbursed;
      _activeCapitalProject = CapitalProjectItem(
        id: old.id,
        siteId: old.siteId,
        title: old.title,
        category: old.category,
        description: old.description,
        totalBudget: old.totalBudget,
        allocationBasis: old.allocationBasis,
        targetStartDate: old.targetStartDate,
        targetCompletionDate: old.targetCompletionDate,
        contractorName: old.contractorName,
        contractorTaxNo: old.contractorTaxNo,
        contractorIban: old.contractorIban,
        contractAmount: old.contractAmount,
        status: old.status,
        collectedAmount: old.collectedAmount,
        disbursedAmount: newDisbursed,
        remainingFundBalance: newRemaining,
        totalUnitsCount: old.totalUnitsCount,
        installmentsCount: old.installmentsCount,
        createdAt: old.createdAt,
      );
    }
    notifyListeners();
    return newDisbursement;
  }
}
