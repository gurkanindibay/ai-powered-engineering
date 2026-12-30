part of 'finance_hub_page.dart';

/// Case actions shared by the full collections list and a selected case.
extension _FinanceHubCaseRow on _FinanceHubViewState {
  Widget _caseRow(BuildContext context, CaseItem c) =>
    FinanceHubRow(
      id: 'case_${c.id}',
      title: '${c.unitLabel} · ${c.debtorType == 'TENANT' ? 'Kiracı' : 'Kat maliki'}${c.debtorName.isEmpty ? '' : ': ${c.debtorName}'}',
      subtitle: [
        if (!c.evidenceReady)
          'Hukuki dayanak eksik: İcra takibi ve delil dosyası için onaylı işletme projesi, demirbaş/yatırım projesi veya ısınma paylaşım kaydı gerekli',
        if (c.kmk25) 'KMK 25 eşiği',
        if (c.limitationWarnings > 0) 'zamanaşımı uyarısı',
        if (c.lawyerName != null) c.lawyerName!,
      ].join(' · '),
      amount: c.outstanding,
      badge: SpStatusBadge(label: c.statusLabel, tone: _caseTone(c.status)),
      actions: [
        if (_manage && c.nextStatus != null)
          FinanceHubAction('case_advance_${c.id}', c.nextStatusLabel!, () async {
            String? lawyer;
            if (c.nextStatus == 'LAWYER_ASSIGNED') {
              lawyer = await showSpTextPrompt(context: context, title: 'Avukat ata', label: 'Avukat adı');
              if (lawyer == null) return;
            }
            await _run(() => _repo.advanceCase(c.id, c.nextStatus!, lawyerName: lawyer), 'Dosya güncellendi.');
          }),
        if (c.evidenceReady)
          FinanceHubAction('case_pack_${c.id}', 'Delil dosyası', () => _download(() => _repo.evidencePackPdf(c.id), 'delil-dosyasi-${c.id}.pdf')),
        if (!c.evidenceReady)
          FinanceHubAction('case_evidence_guide_${c.id}', 'Hukuki dayanak rehberi', () => _showEvidenceGuidance(context, c)),
      ],
    );
}
