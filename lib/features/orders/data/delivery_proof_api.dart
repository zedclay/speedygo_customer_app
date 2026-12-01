import 'package:dio/dio.dart';
import 'package:speedygo_customer_app/core/constants/app_constants.dart';
import 'package:speedygo_customer_app/core/network/api_error_parser.dart';
import 'package:speedygo_customer_app/features/orders/data/delivery_proof_models.dart';

abstract class DeliveryProofClient {
  /// GET ensure-or-read: returns existing PENDING code or issues a new one.
  Future<CustomerDeliveryProof> getOrIssue(String orderId);

  /// POST regenerate: invalidates current code, issues fresh 30-min code.
  Future<CustomerDeliveryProof> regenerate(String orderId);
}

class DeliveryProofApi implements DeliveryProofClient {
  DeliveryProofApi({required Dio dio}) : _dio = dio;

  final Dio _dio;

  @override
  Future<CustomerDeliveryProof> getOrIssue(String orderId) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ApiEndpoints.customerOrderDeliveryProofPath(orderId),
      );
      final data = response.data ?? const <String, dynamic>{};
      return CustomerDeliveryProof.fromJson(data);
    } catch (error) {
      throw mapDioError(error);
    }
  }

  @override
  Future<CustomerDeliveryProof> regenerate(String orderId) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ApiEndpoints.customerOrderDeliveryProofRegeneratePath(orderId),
      );
      final data = response.data ?? const <String, dynamic>{};
      return CustomerDeliveryProof.fromJson(data);
    } catch (error) {
      throw mapDioError(error);
    }
  }
}
