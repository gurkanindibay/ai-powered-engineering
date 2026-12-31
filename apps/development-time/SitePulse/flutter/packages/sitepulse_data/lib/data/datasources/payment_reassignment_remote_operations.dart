part of 'payments_phase3_remote_datasource.dart';

extension PaymentReassignmentRemoteOperations
    on PaymentsPhase3RemoteDatasource {
  Future<PaymentReassignmentPreview> previewPaymentReassignment({
    required String siteId,
    required String receipt,
    required String targetUnitId,
    required String targetPayerRole,
    required String targetPayerName,
    required String reason,
  }) async => PaymentReassignmentPreview.fromJson(
    await _post('/api/v1/payments/reassignments/preview', {
      'site_id': siteId,
      'receipt': receipt,
      'target_unit_id': targetUnitId,
      'target_payer_role': targetPayerRole,
      'target_payer_name': targetPayerName,
      'target_due_ids': <String>[],
      'reason': reason,
    }),
  );

  Future<PaymentReassignment> requestPaymentReassignment({
    required String siteId,
    required String receipt,
    required String targetUnitId,
    required String targetPayerRole,
    required String targetPayerName,
    required String reason,
  }) async => PaymentReassignment.fromJson(
    await _post('/api/v1/payments/reassignments', {
      'site_id': siteId,
      'receipt': receipt,
      'target_unit_id': targetUnitId,
      'target_payer_role': targetPayerRole,
      'target_payer_name': targetPayerName,
      'reason': reason,
    }),
  );

  Future<List<PaymentReassignment>> paymentReassignments() async =>
      _rows(await _get('/api/v1/payments/reassignments'))
          .map(PaymentReassignment.fromJson)
          .toList();

  Future<void> decidePaymentReassignment(
    String id, {
    required String siteId,
    required bool approve,
    String? note,
  }) async {
    await _post('/api/v1/payments/reassignments/$id/decide', {
      'site_id': siteId,
      'approve': approve,
      if (note != null && note.isNotEmpty) 'decision_note': note,
    });
  }
}
