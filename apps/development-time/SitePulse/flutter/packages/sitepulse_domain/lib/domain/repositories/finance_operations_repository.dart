/// Record exchanged with the phase 3 finance endpoints.
typedef FinanceRecord = Map<String, dynamic>;

abstract interface class FinanceOperationsRepository {
  Future<List<FinanceRecord>> units();
  Future<List<FinanceRecord>> leases();

  /// The fault reports of one flat, or of the whole site when [unitId] is null.
  Future<List<FinanceRecord>> issueReports({String? unitId});
  /// The site's published announcements, newest first.
  Future<List<FinanceRecord>> announcements(String siteId);
  Future<void> updateAnnouncement(int id, FinanceRecord body);
  Future<void> withdrawAnnouncement(int id, String siteId);
  Future<void> updateIssueReport(int id, FinanceRecord body);
  Future<void> saveLease(FinanceRecord body);
  Future<FinanceRecord> jointExposure();
  Future<List<int>> rentCertificate(String receipt);
  Future<List<FinanceRecord>> feeds();
  Future<void> createFeed(FinanceRecord body);
  Future<FinanceRecord> syncFeed(int id);
  Future<List<FinanceRecord>> suggest(FinanceRecord body);
  Future<FinanceRecord> bankStatus();
  Future<void> configureBank(FinanceRecord body);
  Future<FinanceRecord> testBank();
  Future<List<FinanceRecord>> heatPeriods();
  Future<void> createHeatPeriod(FinanceRecord body);
  Future<FinanceRecord> heatPeriod(int id);
  Future<void> recordHeatReadings(int id, FinanceRecord body);
  Future<void> approveHeatPeriod(int id);

  /// The per-unit split of an unsaved heating period; stores nothing.
  Future<FinanceRecord> previewHeatPeriod(FinanceRecord body);
  Future<List<FinanceRecord>> unitFloorAreas();
  Future<void> setUnitFloorArea(FinanceRecord body);
  Future<List<FinanceRecord>> meetings();
  Future<void> createMeeting(FinanceRecord body);
  Future<FinanceRecord> meeting(int id);
  Future<void> recordAttendance(int id, FinanceRecord body);
  Future<void> castVote(int id, FinanceRecord body);
  Future<FinanceRecord> closeAgendaItem(int id, FinanceRecord body);
  Future<List<FinanceRecord>> companies();
  Future<void> createCompany(FinanceRecord body);
  Future<FinanceRecord> companyOptions();
  Future<void> updateCompany(int id, FinanceRecord body);
  Future<void> deleteCompany(int id);
  Future<void> updateCompanySite(int id, String siteId, FinanceRecord body);
  Future<void> detachCompanySite(int id, String siteId);
  Future<FinanceRecord> companySummary(int id);
  Future<FinanceRecord> portfolioSummary(int id);
  Future<void> attachSite(int id, FinanceRecord body);
  Future<void> addCompanyMember(int id, FinanceRecord body);
  Future<List<FinanceRecord>> companyMembers(int id);
  Future<void> removeCompanyMember(int id, int membershipId);
  Future<List<FinanceRecord>> feeInvoices(int id);
  /// Issues the period's service invoices, or with `preview: true` only lists
  /// them. Returns the invoices; empty when nothing is left to invoice.
  Future<List<FinanceRecord>> issueFeeInvoices(int id, FinanceRecord body);
}
