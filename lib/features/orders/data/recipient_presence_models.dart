class RecipientPresenceSnapshot {
  const RecipientPresenceSnapshot({
    required this.orderId,
    required this.status,
    this.deliveryId,
    this.assignmentId,
    this.viewerDriverId,
    this.startedAt,
    this.expiresAt,
    this.remainingMs,
    this.endReason,
  });

  final String orderId;
  final String status;
  final String? deliveryId;
  final String? assignmentId;
  final String? viewerDriverId;
  final String? startedAt;
  final String? expiresAt;
  final int? remainingMs;
  final String? endReason;

  bool get isSharing =>
      status == 'ACTIVE' || status == 'LIVE' || status == 'STALE';

  factory RecipientPresenceSnapshot.fromJson(Map<String, dynamic> json) {
    return RecipientPresenceSnapshot(
      orderId: json['orderId'] as String? ?? '',
      status: json['status'] as String? ?? 'IDLE',
      deliveryId: json['deliveryId'] as String?,
      assignmentId: json['assignmentId'] as String?,
      viewerDriverId: json['viewerDriverId'] as String?,
      startedAt: json['startedAt'] as String?,
      expiresAt: json['expiresAt'] as String?,
      remainingMs: json['remainingMs'] is num
          ? (json['remainingMs'] as num).toInt()
          : null,
      endReason: json['endReason'] as String?,
    );
  }
}
