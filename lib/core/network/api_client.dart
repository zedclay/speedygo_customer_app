import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:speedygo_customer_app/core/constants/app_constants.dart';
import 'package:speedygo_customer_app/core/errors/app_exception.dart';
import 'package:speedygo_customer_app/core/network/api_config.dart';
import 'package:speedygo_customer_app/core/network/token_refresher.dart';
import 'package:speedygo_customer_app/features/auth/data/models.dart';

typedef AccessTokenReader = Future<TokenPair?> Function();
typedef OnSessionInvalid = Future<void> Function();

Dio createApiClient({
  required ApiConfig config,
  AccessTokenReader? readSession,
  TokenRefresher? refresher,
  OnSessionInvalid? onSessionInvalid,
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: config.apiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
      headers: const {
        'Accept': 'application/json',
        'X-SpeedyGo-Money-Contract': 'dzd-v2',
        AppConstants.speedyGoAppHeader: AppConstants.speedyGoAppAudience,
      },
    ),
  );
  if (readSession != null && refresher != null) {
    dio.interceptors.add(
      AuthInterceptor(
        dio: dio,
        readSession: readSession,
        refresher: refresher,
        onSessionInvalid: onSessionInvalid,
      ),
    );
  }
  return dio;
}

Dio createRefreshClient({required ApiConfig config}) {
  return Dio(
    BaseOptions(
      baseUrl: config.apiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      headers: const {
        'Accept': 'application/json',
        'X-SpeedyGo-Money-Contract': 'dzd-v2',
        AppConstants.speedyGoAppHeader: AppConstants.speedyGoAppAudience,
      },
    ),
  );
}

class AuthInterceptor extends QueuedInterceptor {
  AuthInterceptor({
    required this._dio,
    required this.readSession,
    required this.refresher,
    this.onSessionInvalid,
  });

  final Dio _dio;
  final AccessTokenReader readSession;
  final TokenRefresher refresher;
  final OnSessionInvalid? onSessionInvalid;

  static const _retryExtra = 'speedygo.retry';

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!_isPublic(options.path)) {
      final session = await readSession();
      final token = session?.accessToken;
      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final status = err.response?.statusCode;
    final alreadyRetried = err.requestOptions.extra[_retryExtra] == true;
    // OTP verification failures on authenticated routes (e.g. C17 delete)
    // are 401s with AUTH_OTP_* codes — not stale access tokens. Do not refresh.
    if (status != 401 ||
        alreadyRetried ||
        _isPublic(err.requestOptions.path) ||
        _isOtpVerificationFailure(err)) {
      // Timeouts and transport errors are not retried. A 401 retry re-sends
      // the original request once after refresh; the first attempt was not
      // authorized, so an additive POST was not applied.
      handler.next(err);
      return;
    }

    final failedAccess = _accessTokenOf(err.requestOptions);
    final session = await readSession();
    if (session == null || session.refreshToken.isEmpty) {
      handler.next(err);
      return;
    }

    try {
      final TokenPair usable;
      if (failedAccess != null &&
          failedAccess.isNotEmpty &&
          session.accessToken != failedAccess) {
        usable = session;
      } else {
        usable = await refresher.ensureFresh(failedAccessToken: failedAccess);
      }
      final request = err.requestOptions;
      request.headers['Authorization'] = 'Bearer ${usable.accessToken}';
      request.extra[_retryExtra] = true;
      final response = await _dio.fetch<dynamic>(request);
      handler.resolve(response);
    } on RefreshAmbiguousException {
      await onSessionInvalid?.call();
      handler.next(err);
    } on ApiException catch (error) {
      if (error.isAuthFailure || error.code == 'AUTH_STALE_REFRESH') {
        await onSessionInvalid?.call();
      }
      handler.next(err);
    } catch (_) {
      handler.next(err);
    }
  }

  String? _accessTokenOf(RequestOptions options) {
    final raw = options.headers['Authorization']?.toString();
    if (raw == null || !raw.startsWith('Bearer ')) {
      return null;
    }
    return raw.substring(7);
  }

  bool _isPublic(String path) {
    return path.contains(ApiEndpoints.otpRequestPath) ||
        path.contains(ApiEndpoints.otpVerifyPath) ||
        path.contains(ApiEndpoints.refreshPath) ||
        path.contains('/public/');
  }

  bool _isOtpVerificationFailure(DioException err) {
    // C17 DELETE /customer/account uses OTP in body; 401 here is never a
    // stale bearer token.
    final path = err.requestOptions.path;
    if (path.contains(ApiEndpoints.customerAccountDeletePath) ||
        path.endsWith('/customer/account')) {
      return true;
    }
    Object? data = err.response?.data;
    if (data is String) {
      try {
        data = jsonDecode(data);
      } catch (_) {
        return false;
      }
    }
    if (data is! Map) {
      return false;
    }
    final error = data['error'];
    if (error is! Map) {
      return false;
    }
    final code = error['code']?.toString() ?? '';
    return code.startsWith('AUTH_OTP_') || code == 'AUTH_INVALID_OTP';
  }
}
