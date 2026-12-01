class SessionParseException implements Exception {
  const SessionParseException();
}

class TokenPair {
  const TokenPair({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.tokenType,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final String tokenType;

  factory TokenPair.fromJson(Map<String, dynamic> json) {
    final access = json['accessToken']?.toString();
    final refresh = json['refreshToken']?.toString();
    final type = json['tokenType']?.toString() ?? 'Bearer';
    final expires = json['expiresIn'];
    if (access == null ||
        access.isEmpty ||
        refresh == null ||
        refresh.isEmpty) {
      throw const SessionParseException();
    }
    return TokenPair(
      accessToken: access,
      refreshToken: refresh,
      expiresIn: expires is int ? expires : int.tryParse('$expires') ?? 0,
      tokenType: type,
    );
  }

  Map<String, dynamic> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresIn': expiresIn,
    'tokenType': tokenType,
  };
}

class AuthMe {
  const AuthMe({
    required this.accountId,
    required this.phone,
    required this.status,
    required this.hasCustomerProfile,
  });

  final String accountId;
  final String? phone;
  final String status;
  final bool hasCustomerProfile;

  factory AuthMe.fromJson(Map<String, dynamic> json) {
    final account = json['account'];
    final profiles = json['profiles'];
    if (account is! Map) {
      throw const SessionParseException();
    }
    return AuthMe(
      accountId: account['id']?.toString() ?? '',
      phone: account['phone']?.toString(),
      status: account['status']?.toString() ?? '',
      hasCustomerProfile: profiles is Map
          ? profiles['hasCustomerProfile'] == true
          : false,
    );
  }
}

class CustomerProfile {
  const CustomerProfile({
    required this.id,
    required this.fullName,
    this.avatarUrl,
  });

  final String id;
  final String fullName;
  final String? avatarUrl;

  factory CustomerProfile.fromJson(Map<String, dynamic> json) {
    return CustomerProfile(
      id: json['id']?.toString() ?? '',
      fullName: json['fullName']?.toString() ?? '',
      avatarUrl: json['avatarUrl']?.toString(),
    );
  }
}

class CustomerAddress {
  const CustomerAddress({
    required this.id,
    required this.label,
    required this.addressText,
    required this.isDefault,
    this.latitude,
    this.longitude,
    this.building,
    this.floor,
    this.entrance,
    this.landmark,
    // C02: recipient contact — independent of the account's auth phone.
    this.recipientName,
    this.recipientPhone,
  });

  final String id;
  final String label;
  final String addressText;
  final bool isDefault;
  final double? latitude;
  final double? longitude;
  final String? building;
  final String? floor;
  final String? entrance;
  final String? landmark;
  /// C02: Optional name for the person at this address (e.g. a family member).
  final String? recipientName;
  /// C02: Optional contact phone for the recipient. NOT the account auth phone.
  final String? recipientPhone;

  factory CustomerAddress.fromJson(Map<String, dynamic> json) {
    return CustomerAddress(
      id: json['id']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      addressText: json['addressText']?.toString() ?? '',
      isDefault: json['isDefault'] == true,
      latitude: _parseCoord(json['latitude']),
      longitude: _parseCoord(json['longitude']),
      building: _optionalText(json['building']),
      floor: _optionalText(json['floor']),
      entrance: _optionalText(json['entrance']),
      landmark: _optionalText(json['landmark']),
      recipientName: _optionalText(json['recipientName']),
      recipientPhone: _optionalText(json['recipientPhone']),
    );
  }

  CustomerAddress copyWith({
    String? id,
    String? label,
    String? addressText,
    bool? isDefault,
    double? latitude,
    double? longitude,
    String? building,
    String? floor,
    String? entrance,
    String? landmark,
    String? recipientName,
    String? recipientPhone,
  }) {
    return CustomerAddress(
      id: id ?? this.id,
      label: label ?? this.label,
      addressText: addressText ?? this.addressText,
      isDefault: isDefault ?? this.isDefault,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      building: building ?? this.building,
      floor: floor ?? this.floor,
      entrance: entrance ?? this.entrance,
      landmark: landmark ?? this.landmark,
      recipientName: recipientName ?? this.recipientName,
      recipientPhone: recipientPhone ?? this.recipientPhone,
    );
  }

  /// Contract `label`, or `addressText` when the label is empty.
  String get displayLabel {
    final trimmed = label.trim();
    if (trimmed.isNotEmpty) {
      return trimmed;
    }
    return addressText.trim();
  }
}

String? _optionalText(Object? value) {
  if (value == null) {
    return null;
  }
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

double? _parseCoord(Object? value) {
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value.trim());
  }
  return null;
}

class CustomerMe {
  const CustomerMe({
    required this.customerProfileExists,
    required this.profileComplete,
    required this.addressReady,
    this.profile,
    this.addresses = const [],
    this.defaultAddressId,
  });

  final bool customerProfileExists;
  final bool profileComplete;
  final bool addressReady;
  final CustomerProfile? profile;
  final List<CustomerAddress> addresses;
  final String? defaultAddressId;

  factory CustomerMe.fromJson(Map<String, dynamic> json) {
    final profileJson = json['profile'];
    final defaultId = json['defaultAddressId']?.toString();
    return CustomerMe(
      customerProfileExists: json['customerProfileExists'] == true,
      profileComplete: json['profileComplete'] == true,
      addressReady: json['addressReady'] == true,
      profile: profileJson is Map<String, dynamic>
          ? CustomerProfile.fromJson(profileJson)
          : profileJson is Map
          ? CustomerProfile.fromJson(Map<String, dynamic>.from(profileJson))
          : null,
      addresses: _parseAddresses(json['addresses']),
      defaultAddressId: defaultId == null || defaultId.isEmpty
          ? null
          : defaultId,
    );
  }

  String? get displayName {
    final name = profile?.fullName.trim();
    if (name == null || name.isEmpty) {
      return null;
    }
    return name;
  }

  /// Server default address only. Home may show a temporary selection separately.
  CustomerAddress? get deliveryAddress {
    if (addresses.isEmpty) {
      return null;
    }
    if (defaultAddressId != null) {
      for (final address in addresses) {
        if (address.id == defaultAddressId) {
          return address;
        }
      }
    }
    for (final address in addresses) {
      if (address.isDefault) {
        return address;
      }
    }
    return null;
  }

  /// Uses the contract `label`, or `addressText` when the label is empty.
  String? get deliverToLabel {
    final address = deliveryAddress;
    if (address == null) {
      return null;
    }
    final label = address.displayLabel;
    return label.isEmpty ? null : label;
  }
}

List<CustomerAddress> _parseAddresses(Object? raw) {
  if (raw is! List) {
    return const [];
  }
  final addresses = <CustomerAddress>[];
  for (final item in raw) {
    if (item is! Map) {
      continue;
    }
    final address = CustomerAddress.fromJson(Map<String, dynamic>.from(item));
    if (address.id.isEmpty) {
      continue;
    }
    addresses.add(address);
  }
  return addresses;
}

class OtpRequestBody {
  const OtpRequestBody({required this.identifier});

  final String identifier;

  Map<String, dynamic> toJson() => {
    'channel': 'PHONE',
    'identifier': identifier,
    'purpose': 'AUTHENTICATE',
  };
}

class OtpVerifyBody {
  const OtpVerifyBody({
    required this.identifier,
    required this.code,
    required this.platform,
    required this.appVersion,
    this.deviceId,
    this.deviceName,
  });

  final String identifier;
  final String code;
  final String platform;
  final String appVersion;
  final String? deviceId;
  final String? deviceName;

  Map<String, dynamic> toJson() {
    return {
      'channel': 'PHONE',
      'identifier': identifier,
      'purpose': 'AUTHENTICATE',
      'code': code,
      'platform': platform,
      'appVersion': appVersion,
      if (deviceId != null) 'deviceId': deviceId,
      if (deviceName != null) 'deviceName': deviceName,
    };
  }
}

/// Response from `DELETE /customer/account`.
class CustomerAccountDeletionResult {
  const CustomerAccountDeletionResult({
    required this.status,
    required this.deleted,
    required this.alreadyApplied,
    required this.retentionNotice,
    required this.sessionsRevoked,
    this.reason,
    this.nextStep,
  });

  final String status;
  final bool deleted;
  final bool alreadyApplied;
  final String retentionNotice;
  final int sessionsRevoked;
  final String? reason;
  final String? nextStep;

  factory CustomerAccountDeletionResult.fromJson(Map<String, dynamic> json) {
    return CustomerAccountDeletionResult(
      status: json['status']?.toString() ?? 'COMPLETED',
      deleted: json['deleted'] == true,
      alreadyApplied: json['alreadyApplied'] == true,
      retentionNotice: json['retentionNotice']?.toString() ?? '',
      sessionsRevoked: json['sessionsRevoked'] is int
          ? json['sessionsRevoked'] as int
          : int.tryParse('${json['sessionsRevoked']}') ?? 0,
      reason: json['reason']?.toString(),
      nextStep: json['nextStep']?.toString(),
    );
  }
}

/// Account-owned auth session row from `GET /auth/sessions`.
class AuthSession {
  const AuthSession({
    required this.id,
    required this.deviceId,
    required this.platform,
    required this.deviceName,
    required this.createdAt,
    required this.expiresAt,
    required this.revoked,
    required this.currentSession,
  });

  final String id;
  final String? deviceId;
  final String? platform;
  final String? deviceName;
  final String createdAt;
  final String expiresAt;
  final bool revoked;
  final bool currentSession;

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString();
    if (id == null || id.isEmpty) {
      throw const SessionParseException();
    }
    return AuthSession(
      id: id,
      deviceId: json['deviceId']?.toString(),
      platform: json['platform']?.toString(),
      deviceName: json['deviceName']?.toString(),
      createdAt: json['createdAt']?.toString() ?? '',
      expiresAt: json['expiresAt']?.toString() ?? '',
      revoked: json['revoked'] == true,
      currentSession: json['currentSession'] == true,
    );
  }
}
