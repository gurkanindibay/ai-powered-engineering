import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';

/// Owns bank setup state and its repository-backed operations.
class ReconciliationController extends ChangeNotifier {
  ReconciliationController({
    required ReconciliationRepository repository,
    required this.isTestModeProvider,
    required this.siteIdProvider,
    required this.activeUnitSiteIdProvider,
    required this.userIdProvider,
    required this.requestIsCurrent,
  }) : _repository = repository;

  final ReconciliationRepository _repository;
  final bool Function() isTestModeProvider;
  final String? Function() siteIdProvider;
  final String? Function() activeUnitSiteIdProvider;
  final String Function() userIdProvider;
  final bool Function(int?) requestIsCurrent;

  bool get _isTestMode => isTestModeProvider();

  List<BankCatalogEntry>? _bankCatalog;
  List<BankCatalogEntry>? get bankCatalogOrNull => _bankCatalog;
  List<BankCatalogEntry> get bankCatalog => _bankCatalog ?? const [];
  set bankCatalogOrNull(List<BankCatalogEntry>? value) => _bankCatalog = value;

  SiteBankAccount? _siteBankAccount;
  SiteBankAccount? get siteBankAccount => _siteBankAccount;
  set siteBankAccount(SiteBankAccount? value) => _siteBankAccount = value;

  String? _bankStatementError;
  String? get bankStatementError => _bankStatementError;
  set bankStatementError(String? value) => _bankStatementError = value;

  Future<void> fetchBankCatalog() async {
    if (_bankCatalog != null) return;
    try {
      _bankCatalog = await _repository.banks();
      notifyListeners();
    } catch (error) {
      AppLogger.warn(
        'Fetch bank catalogue error',
        tag: 'ReconciliationController',
        error: error,
      );
    }
  }

  bool configureBankAccount({
    required String bankCode,
    required String iban,
    required String accountHolder,
  }) {
    final bank = SupportedBank.fromCode(bankCode);
    if (bank == null) {
      _bankStatementError = 'Geçersiz banka kodu: $bankCode';
      notifyListeners();
      return false;
    }
    final cleanIban = iban.replaceAll(' ', '').toUpperCase();
    if (!cleanIban.startsWith('TR') || cleanIban.length != 26) {
      _bankStatementError =
          'Geçersiz IBAN! Türk IBAN numarası TR ile başlamalı ve 26 haneli olmalıdır.';
      notifyListeners();
      return false;
    }
    if (accountHolder.trim().isEmpty) {
      _bankStatementError = 'Hesap sahibi adı / unvanı boş bırakılamaz.';
      notifyListeners();
      return false;
    }

    final effectiveSiteId =
        siteIdProvider() ?? activeUnitSiteIdProvider() ?? '1';
    _siteBankAccount = SiteBankAccount(
      id: '1',
      siteId: effectiveSiteId,
      bankCode: bank.code,
      bankName: bank.displayName,
      iban: cleanIban,
      accountHolder: accountHolder.trim(),
      statementFormat: bank.statementFormat,
      isActive: true,
      configuredBy: userIdProvider(),
      updatedAt: DateTime.now(),
    );
    _bankStatementError = null;
    notifyListeners();

    if (!_isTestMode) {
      unawaited(_syncBankAccountToRepository(
        siteId: effectiveSiteId,
        bankCode: bank.code,
        iban: cleanIban,
        accountHolder: accountHolder.trim(),
      ));
    }
    return true;
  }

  Future<void> fetchBankAccount([
    String? siteId,
    int? requestGeneration,
  ]) async {
    if (_isTestMode) return;
    final effectiveSiteId =
        siteId ?? siteIdProvider() ?? activeUnitSiteIdProvider();
    if (effectiveSiteId == null || effectiveSiteId.isEmpty) return;
    try {
      final account = await _repository.bankAccount(effectiveSiteId);
      if (!requestIsCurrent(requestGeneration)) return;
      _siteBankAccount = account;
      notifyListeners();
    } catch (error) {
      AppLogger.warn(
        'Fetch bank account error',
        tag: 'ReconciliationController',
        error: error,
      );
    }
  }

  Future<void> _syncBankAccountToRepository({
    required String siteId,
    required String bankCode,
    required String iban,
    required String accountHolder,
  }) async {
    try {
      final account = await _repository.saveBankAccount(
        siteId: siteId,
        bankCode: bankCode,
        iban: iban,
        accountHolder: accountHolder,
        configuredBy: userIdProvider(),
      );
      if (account != null) {
        _siteBankAccount = account;
        notifyListeners();
      }
    } catch (error) {
      AppLogger.warn(
        'Sync bank account error',
        tag: 'ReconciliationController',
        error: error,
      );
    }
  }
}
