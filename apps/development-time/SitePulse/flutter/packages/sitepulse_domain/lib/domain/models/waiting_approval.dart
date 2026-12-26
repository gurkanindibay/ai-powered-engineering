/// Requests of one approval queue that wait for the signed-in approver.
class WaitingApproval {
  final String queue;
  final int count;

  const WaitingApproval({required this.queue, required this.count});

  factory WaitingApproval.fromJson(Map<String, dynamic> j) => WaitingApproval(
    queue: j['queue']?.toString() ?? '',
    count: (j['count'] as num?)?.toInt() ?? 0,
  );
}
