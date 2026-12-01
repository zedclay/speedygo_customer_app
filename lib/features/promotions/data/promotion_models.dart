class PromotionParseException implements Exception {
  const PromotionParseException([this.message = 'Invalid promotion payload']);

  final String message;

  @override
  String toString() => message;
}

enum PromotionDiscountKind { fixedMinor, rateBps }

class DiscoverablePromotion {
  const DiscoverablePromotion({
    required this.id,
    required this.code,
    required this.discountKind,
    required this.value,
    required this.startsAt,
    required this.endsAt,
    this.eligible = true,
    this.customerLabel,
    this.merchantId,
    this.branchId,
    this.merchantName,
    this.coverImageUrl,
    this.minSpendMinor,
  });

  final String id;
  final String code;
  final PromotionDiscountKind discountKind;
  final int value;
  final String startsAt;
  final String endsAt;
  /// True when the promotion window is currently open (active, startsAt ≤ now < endsAt).
  /// False for upcoming or expired promotions.
  /// Defaults to true for backward-compat with older API responses.
  final bool eligible;
  final String? customerLabel;
  final String? merchantId;
  final String? branchId;
  final String? merchantName;
  final String? coverImageUrl;
  final String? minSpendMinor;

  bool get hasMerchantAssociation =>
      merchantName != null &&
      merchantName!.isNotEmpty &&
      branchId != null &&
      branchId!.isNotEmpty;

  factory DiscoverablePromotion.fromJson(Map<String, dynamic> json) {
    final kind = json['discountKind']?.toString();
    final discountKind = switch (kind) {
      'FIXED_MINOR' => PromotionDiscountKind.fixedMinor,
      'RATE_BPS' => PromotionDiscountKind.rateBps,
      _ => throw const PromotionParseException('discountKind is invalid'),
    };
    final value = json['value'];
    if (value is! int || value <= 0) {
      throw const PromotionParseException('value must be a positive integer');
    }
    final id = json['id']?.toString();
    final code = json['code']?.toString();
    final startsAt = json['startsAt']?.toString();
    final endsAt = json['endsAt']?.toString();
    if (id == null || id.isEmpty || code == null || code.isEmpty) {
      throw const PromotionParseException('id and code are required');
    }
    if (startsAt == null ||
        startsAt.isEmpty ||
        endsAt == null ||
        endsAt.isEmpty) {
      throw const PromotionParseException('window timestamps are required');
    }
    final rawLabel = json['customerLabel']?.toString().trim();
    String? optionalText(String key) {
      final raw = json[key]?.toString().trim();
      if (raw == null || raw.isEmpty || raw == 'null') {
        return null;
      }
      return raw;
    }

    // eligible defaults to true for backward-compat when field absent
    final eligibleRaw = json['eligible'];
    final eligible = eligibleRaw is bool ? eligibleRaw : true;

    return DiscoverablePromotion(
      id: id,
      code: code,
      discountKind: discountKind,
      value: value,
      startsAt: startsAt,
      endsAt: endsAt,
      eligible: eligible,
      customerLabel: rawLabel == null || rawLabel.isEmpty ? null : rawLabel,
      merchantId: optionalText('merchantId'),
      branchId: optionalText('branchId'),
      merchantName: optionalText('merchantName'),
      coverImageUrl: optionalText('coverImageUrl'),
      minSpendMinor: optionalText('minSpendMinor'),
    );
  }
}

List<DiscoverablePromotion> parseDiscoverablePromotionList(
  Map<String, dynamic> json,
) {
  final raw = json['items'];
  if (raw is! List) {
    throw const PromotionParseException('items must be a list');
  }
  return raw.map((item) {
    if (item is Map<String, dynamic>) {
      return DiscoverablePromotion.fromJson(item);
    }
    if (item is Map) {
      return DiscoverablePromotion.fromJson(Map<String, dynamic>.from(item));
    }
    throw const PromotionParseException('promotion must be an object');
  }).toList();
}
