import 'package:dio/dio.dart';
import 'package:speedygo_customer_app/core/constants/app_constants.dart';
import 'package:speedygo_customer_app/features/orders/data/recipient_presence_models.dart';

abstract class RecipientPresenceClient {
  Future<RecipientPresenceSnapshot> get(String orderId);
  Future<RecipientPresenceSnapshot> start(String orderId);
  Future<RecipientPresenceSnapshot> stop(String orderId);
  Future<void> publishLocation({
    required String orderId,
    required double latitude,
    required double longitude,
    double? accuracyMeters,
  });
}

class RecipientPresenceApi implements RecipientPresenceClient {
  RecipientPresenceApi(this._dio);

  final Dio _dio;

  @override
  Future<RecipientPresenceSnapshot> get(String orderId) async {
    final response = await _dio.get(
      ApiEndpoints.customerOrderRecipientPresencePath(orderId),
    );
    return RecipientPresenceSnapshot.fromJson(
      Map<String, dynamic>.from(response.data as Map),
    );
  }

  @override
  Future<RecipientPresenceSnapshot> start(String orderId) async {
    final response = await _dio.post(
      ApiEndpoints.customerOrderRecipientPresenceStartPath(orderId),
    );
    return RecipientPresenceSnapshot.fromJson(
      Map<String, dynamic>.from(response.data as Map),
    );
  }

  @override
  Future<RecipientPresenceSnapshot> stop(String orderId) async {
    final response = await _dio.post(
      ApiEndpoints.customerOrderRecipientPresenceStopPath(orderId),
    );
    return RecipientPresenceSnapshot.fromJson(
      Map<String, dynamic>.from(response.data as Map),
    );
  }

  @override
  Future<void> publishLocation({
    required String orderId,
    required double latitude,
    required double longitude,
    double? accuracyMeters,
  }) async {
    await _dio.post(
      ApiEndpoints.customerOrderRecipientPresenceLocationPath(orderId),
      data: {
        'latitude': latitude,
        'longitude': longitude,
        if (accuracyMeters != null) 'accuracyMeters': accuracyMeters,
      },
    );
  }
}
