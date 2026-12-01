import 'package:speedygo_customer_app/core/errors/app_exception.dart';
import 'package:speedygo_customer_app/features/auth/data/models.dart';

class AddressParseException implements Exception {
  const AddressParseException([this.message = 'Invalid address payload']);

  final String message;

  @override
  String toString() => message;
}

class AddressUncertainException extends UnexpectedException {
  const AddressUncertainException()
    : super(
        'L’enregistrement n’a pas pu être confirmé. Vos saisies ont été conservées.',
        code: 'ADDRESS_MUTATION_UNCERTAIN',
      );
}

String? emptyToNull(String? value) {
  final trimmed = value?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

class CreateAddressRequest {
  const CreateAddressRequest({
    required this.label,
    required this.addressText,
    required this.latitude,
    required this.longitude,
    this.building = '',
    this.floor = '',
    this.entrance = '',
    this.landmark = '',
    // C02: recipient contact fields — optional, independent of auth phone.
    this.recipientName,
    this.recipientPhone,
  });

  final String label;
  final String addressText;
  final double latitude;
  final double longitude;
  final String building;
  final String floor;
  final String entrance;
  final String landmark;
  /// C02: Optional name for the person at this delivery address.
  final String? recipientName;
  /// C02: Optional contact phone for the recipient. NOT the account auth phone.
  final String? recipientPhone;

  Map<String, dynamic> toJson() => {
    'label': label,
    'addressText': addressText,
    'latitude': latitude,
    'longitude': longitude,
    'building': emptyToNull(building),
    'floor': emptyToNull(floor),
    'entrance': emptyToNull(entrance),
    'landmark': emptyToNull(landmark),
    if (emptyToNull(recipientName) != null) 'recipientName': emptyToNull(recipientName),
    if (emptyToNull(recipientPhone) != null) 'recipientPhone': emptyToNull(recipientPhone),
  };
}

class UpdateAddressRequest {
  const UpdateAddressRequest({
    this.label,
    this.addressText,
    this.latitude,
    this.longitude,
    this.building,
    this.floor,
    this.entrance,
    this.landmark,
    this.patchDetails = false,
    // C02: recipient contact fields.
    this.patchRecipient = false,
    this.recipientName,
    this.recipientPhone,
  });

  final String? label;
  final String? addressText;
  final double? latitude;
  final double? longitude;
  final String? building;
  final String? floor;
  final String? entrance;
  final String? landmark;
  final bool patchDetails;
  /// C02: When true, include recipientName/recipientPhone in the payload (even as null to clear them).
  final bool patchRecipient;
  final String? recipientName;
  final String? recipientPhone;

  Map<String, dynamic> toJson() {
    return {
      if (label != null) 'label': label,
      if (addressText != null) 'addressText': addressText,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
      if (patchDetails) 'building': emptyToNull(building),
      if (patchDetails) 'floor': emptyToNull(floor),
      if (patchDetails) 'entrance': emptyToNull(entrance),
      if (patchDetails) 'landmark': emptyToNull(landmark),
      // C02: explicitly send null to clear, or string to set.
      if (patchRecipient) 'recipientName': emptyToNull(recipientName),
      if (patchRecipient) 'recipientPhone': emptyToNull(recipientPhone),
    };
  }
}

List<CustomerAddress> parseAddressList(Map<String, dynamic> json) {
  final raw = json['addresses'];
  if (raw is! List) {
    throw const AddressParseException('addresses must be an array');
  }
  final addresses = <CustomerAddress>[];
  for (final item in raw) {
    if (item is! Map) {
      throw const AddressParseException('address must be an object');
    }
    final address = CustomerAddress.fromJson(Map<String, dynamic>.from(item));
    if (address.id.isEmpty) {
      throw const AddressParseException('id is required');
    }
    addresses.add(address);
  }
  return addresses;
}

CustomerAddress parseAddress(Map<String, dynamic> json) {
  final address = CustomerAddress.fromJson(json);
  if (address.id.isEmpty) {
    throw const AddressParseException('id is required');
  }
  return address;
}
