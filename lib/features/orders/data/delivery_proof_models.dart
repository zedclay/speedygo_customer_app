/// CU036 — Customer delivery proof models.
/// The 4-digit code is shown to the Customer to share with the Driver at dropoff.
/// Never included in Driver tracking DTOs.

class CustomerDeliveryProof {
  const CustomerDeliveryProof({
    required this.deliveryCode,
    required this.status,
    required this.expiresAt,
    required this.assignmentId,
    required this.assignmentVersion,
    required this.attemptsRemaining,
  });

  /// Plaintext 4-digit code from the server. Never log or persist.
  final String deliveryCode;

  /// PENDING | EXPIRED | CONSUMED | LOCKED | INVALIDATED
  final String status;

  /// ISO 8601 expiry time.
  final String expiresAt;

  final String assignmentId;
  final int assignmentVersion;

  /// How many wrong Driver attempts remain before lockout.
  final int attemptsRemaining;

  bool get isPending => status == 'PENDING';

  bool get isExpired {
    try {
      return DateTime.parse(expiresAt).isBefore(DateTime.now());
    } catch (_) {
      return false;
    }
  }

  factory CustomerDeliveryProof.fromJson(Map<String, dynamic> json) {
    return CustomerDeliveryProof(
      deliveryCode: json['deliveryCode']?.toString() ?? '',
      status: json['status']?.toString() ?? '',
      expiresAt: json['expiresAt']?.toString() ?? '',
      assignmentId: json['assignmentId']?.toString() ?? '',
      assignmentVersion: json['assignmentVersion'] is int
          ? json['assignmentVersion'] as int
          : int.tryParse('${json['assignmentVersion']}') ?? 1,
      attemptsRemaining: json['attemptsRemaining'] is int
          ? json['attemptsRemaining'] as int
          : int.tryParse('${json['attemptsRemaining']}') ?? 0,
    );
  }
}
