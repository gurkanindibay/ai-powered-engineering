/// Turkish UI labels for collection cases, payment plans, and installments.
abstract final class CollectionStatusLabels {
  static String caseStatus(String status) => switch (status) {
        'REMINDED' => 'Hatırlatma gönderildi',
        'NOTICE_SENT' => 'İhtar gönderildi',
        'MEDIATION' => 'Arabuluculukta',
        'LAWYER_ASSIGNED' => 'Avukat atandı',
        'ICRA_FILED' => 'İcra başlatıldı',
        'COLLECTED' => 'Tahsil edildi',
        'WRITTEN_OFF' => 'Terkin edildi',
        _ => status,
      };

  static String caseNextStatus(String nextStatus) => switch (nextStatus) {
        'NOTICE_SENT' => 'İhtar gönderildi olarak işaretle',
        'MEDIATION' => 'Arabuluculuğa geçir',
        'LAWYER_ASSIGNED' => 'Avukat ata',
        'ICRA_FILED' => 'İcra takibi başlat',
        'COLLECTED' => 'Tahsil edildi olarak kapat',
        _ => 'İlerlet: $nextStatus',
      };

  static String planStatus(String status) => switch (status) {
        'ACTIVE' => 'Aktif',
        'PENDING' || 'PENDING_APPROVAL' => 'Onay bekliyor',
        'COMPLETED' => 'Tamamlandı',
        'BROKEN' => 'Bozuldu',
        'CANCELLED' => 'İptal edildi',
        'REJECTED' => 'Reddedildi',
        _ => status,
      };

  static String installmentStatus(String status) => switch (status) {
        'PAID' => 'Ödendi',
        'PARTIAL' => 'Kısmi ödendi',
        'DUE' => 'Vadesi gelmedi',
        'OVERDUE' => 'Gecikmiş',
        _ => status,
      };
}
