import 'dart:convert';

import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';

import 'sitepulse_api_client.dart';

class FinanceOperationsRemoteDatasource implements FinanceOperationsRepository {
  final SitePulseApiClient _client;

  FinanceOperationsRemoteDatasource(this._client);

  static const _timeout = Duration(seconds: 15);
  static const _json = {'Content-Type': 'application/json'};

  Future<dynamic> _get(String path, [Map<String, String>? query]) async =>
      _client.decode(
        await _client.get(_client.uri(path, query)).timeout(_timeout),
      );

  Future<dynamic> _post(String path, [Object? body]) async => _client.decode(
    await _client
        .post(_client.uri(path), headers: _json, body: jsonEncode(body))
        .timeout(_timeout),
  );

  Future<dynamic> _put(String path, Object body) async => _client.decode(
    await _client
        .put(_client.uri(path), headers: _json, body: jsonEncode(body))
        .timeout(_timeout),
  );

  Future<dynamic> _delete(String path, [Map<String, String>? query]) async =>
      _client.decode(
        await _client.delete(_client.uri(path, query)).timeout(_timeout),
      );

  Future<List<int>> _bytes(String path) async {
    final response = await _client.get(_client.uri(path)).timeout(_timeout);
    if (response.statusCode != 200) _client.decode(response);
    return response.bodyBytes;
  }

  @override
  Future<List<FinanceRecord>> units() async =>
      (await _get('/api/v1/site-admin/units') as List).cast<FinanceRecord>();

  @override
  Future<List<FinanceRecord>> leases() async =>
      (await _get('/api/v1/leases') as List).cast<FinanceRecord>();

  @override
  Future<List<FinanceRecord>> issueReports({String? unitId}) async =>
      (await _get(
                unitId == null
                    ? '/api/v1/resident-requests/issue-reports'
                    : '/api/v1/residents/$unitId/issue-reports',
              )
              as List)
          .cast<FinanceRecord>();

  @override
  Future<List<FinanceRecord>> announcements(String siteId) async =>
      ((await _get('/api/v1/announcements', {'site_id': siteId})
                  as FinanceRecord)['items']
              as List)
          .cast<FinanceRecord>();

  @override
  Future<void> updateAnnouncement(int id, FinanceRecord body) async {
    await _put('/api/v1/announcements/$id', body);
  }

  @override
  Future<void> withdrawAnnouncement(int id, String siteId) async {
    await _delete('/api/v1/announcements/$id', {'site_id': siteId});
  }

  @override
  Future<void> updateIssueReport(int id, FinanceRecord body) async {
    await _post('/api/v1/resident-requests/issue-reports/$id/status', body);
  }

  @override
  Future<void> saveLease(FinanceRecord body) async {
    await _post('/api/v1/leases', body);
  }

  @override
  Future<FinanceRecord> jointExposure() async =>
      await _get('/api/v1/leases/joint-exposure') as FinanceRecord;

  @override
  Future<List<int>> rentCertificate(String receipt) async => _bytes(
    '/api/v1/payments/receipts/${Uri.encodeComponent(receipt)}/rent-deduction-certificate',
  );

  @override
  Future<List<FinanceRecord>> feeds() async =>
      (await _get('/api/v1/bank-matching/feeds') as List).cast<FinanceRecord>();

  @override
  Future<void> createFeed(FinanceRecord body) async {
    await _post('/api/v1/bank-matching/feeds', body);
  }

  @override
  Future<FinanceRecord> syncFeed(int id) async =>
      await _post('/api/v1/bank-matching/feeds/$id/sync') as FinanceRecord;

  @override
  Future<List<FinanceRecord>> suggest(FinanceRecord body) async =>
      (await _post('/api/v1/bank-matching/suggest', body) as List)
          .cast<FinanceRecord>();

  @override
  Future<FinanceRecord> bankStatus() async =>
      await _get('/api/v1/bank/kuveyt-turk/status') as FinanceRecord;

  @override
  Future<void> configureBank(FinanceRecord body) async {
    await _post('/api/v1/bank/kuveyt-turk/configure', body);
  }

  @override
  Future<FinanceRecord> testBank() async =>
      await _post('/api/v1/bank/kuveyt-turk/test-connection') as FinanceRecord;

  @override
  Future<List<FinanceRecord>> heatPeriods() async =>
      (await _get('/api/v1/heat-share/periods') as List).cast<FinanceRecord>();

  @override
  Future<void> createHeatPeriod(FinanceRecord body) async {
    await _post('/api/v1/heat-share/periods', body);
  }

  @override
  Future<FinanceRecord> previewHeatPeriod(FinanceRecord body) async =>
      await _post('/api/v1/heat-share/preview', body) as FinanceRecord;

  @override
  Future<List<FinanceRecord>> unitFloorAreas() async =>
      (await _get('/api/v1/heat-share/unit-areas') as List)
          .cast<FinanceRecord>();

  @override
  Future<void> setUnitFloorArea(FinanceRecord body) async {
    await _put('/api/v1/heat-share/unit-areas', body);
  }

  @override
  Future<FinanceRecord> heatPeriod(int id) async =>
      await _get('/api/v1/heat-share/periods/$id') as FinanceRecord;

  @override
  Future<void> recordHeatReadings(int id, FinanceRecord body) async {
    await _put('/api/v1/heat-share/periods/$id/readings', body);
  }

  @override
  Future<void> approveHeatPeriod(int id) async {
    await _post('/api/v1/heat-share/periods/$id/approve');
  }

  @override
  Future<List<FinanceRecord>> meetings() async =>
      (await _get('/api/v1/assembly/meetings') as List).cast<FinanceRecord>();

  @override
  Future<void> createMeeting(FinanceRecord body) async {
    await _post('/api/v1/assembly/meetings', body);
  }

  @override
  Future<FinanceRecord> meeting(int id) async =>
      await _get('/api/v1/assembly/meetings/$id') as FinanceRecord;

  @override
  Future<void> recordAttendance(int id, FinanceRecord body) async {
    await _post('/api/v1/assembly/meetings/$id/attendance', body);
  }

  @override
  Future<void> castVote(int id, FinanceRecord body) async {
    await _post('/api/v1/assembly/agenda-items/$id/votes', body);
  }

  @override
  Future<FinanceRecord> closeAgendaItem(int id, FinanceRecord body) async =>
      await _post('/api/v1/assembly/agenda-items/$id/close', body)
          as FinanceRecord;

  @override
  Future<List<FinanceRecord>> companies() async =>
      (await _get('/api/v1/saas/companies') as List).cast<FinanceRecord>();

  @override
  Future<void> createCompany(FinanceRecord body) async {
    await _post('/api/v1/saas/companies', body);
  }

  @override
  Future<void> updateCompany(int id, FinanceRecord body) async {
    await _put('/api/v1/saas/companies/$id', body);
  }

  @override
  Future<void> deleteCompany(int id) async {
    await _delete('/api/v1/saas/companies/$id');
  }

  @override
  Future<void> updateCompanySite(
    int id,
    String siteId,
    FinanceRecord body,
  ) async {
    await _put('/api/v1/saas/companies/$id/sites/$siteId', body);
  }

  @override
  Future<void> detachCompanySite(int id, String siteId) async {
    await _delete('/api/v1/saas/companies/$id/sites/$siteId');
  }

  @override
  Future<FinanceRecord> companyOptions() async =>
      await _get('/api/v1/saas/company-options') as FinanceRecord;

  @override
  Future<FinanceRecord> companySummary(int id) async =>
      await _get('/api/v1/saas/companies/$id/summary') as FinanceRecord;

  @override
  Future<FinanceRecord> portfolioSummary(int id) async =>
      await _get('/api/v1/portfolio/companies/$id/summary') as FinanceRecord;

  @override
  Future<void> attachSite(int id, FinanceRecord body) async {
    await _post('/api/v1/saas/companies/$id/sites', body);
  }

  @override
  Future<void> addCompanyMember(int id, FinanceRecord body) async {
    await _post('/api/v1/saas/companies/$id/members', body);
  }

  @override
  Future<List<FinanceRecord>> companyMembers(int id) async =>
      (await _get('/api/v1/saas/companies/$id/members') as List)
          .cast<FinanceRecord>();

  @override
  Future<void> removeCompanyMember(int id, int membershipId) async {
    await _delete('/api/v1/saas/companies/$id/members/$membershipId');
  }

  @override
  Future<List<FinanceRecord>> feeInvoices(int id) async =>
      (await _get('/api/v1/saas/companies/$id/fee-invoices') as List)
          .cast<FinanceRecord>();

  @override
  Future<List<FinanceRecord>> issueFeeInvoices(
    int id,
    FinanceRecord body,
  ) async =>
      (await _post('/api/v1/saas/companies/$id/fee-invoices', body) as List)
          .cast<FinanceRecord>();
}
