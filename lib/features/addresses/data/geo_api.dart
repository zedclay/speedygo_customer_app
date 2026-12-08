import 'package:dio/dio.dart';
import 'package:speedygo_customer_app/core/constants/app_constants.dart';
import 'package:speedygo_customer_app/core/errors/app_exception.dart';
import 'package:speedygo_customer_app/core/network/api_error_parser.dart';

class PlaceSuggestion {
  const PlaceSuggestion({required this.placeId, required this.text});

  final String placeId;
  final String text;
}

class PlaceDetails {
  const PlaceDetails({
    required this.placeId,
    required this.latitude,
    required this.longitude,
    this.formattedAddress,
  });

  final String placeId;
  final double latitude;
  final double longitude;
  final String? formattedAddress;
}

class GeoClient {
  GeoClient(this._dio);

  final Dio _dio;

  Future<List<PlaceSuggestion>> autocomplete({
    required String q,
    String language = 'fr',
    int generation = 0,
    String? sessionToken,
  }) async {
    try {
      final token = sessionToken?.trim();
      final response = await _dio.get<Map<String, dynamic>>(
        ApiEndpoints.geoPlacesAutocompletePath,
        queryParameters: {
          'q': q,
          'language': language,
          if (token != null && token.isNotEmpty) 'sessionToken': token,
        },
      );
      final raw = response.data?['suggestions'];
      if (raw is! List) {
        return const [];
      }
      return raw
          .whereType<Map>()
          .map(
            (row) => PlaceSuggestion(
              placeId: row['placeId']?.toString() ?? '',
              text: row['text']?.toString() ?? '',
            ),
          )
          .where((row) => row.placeId.isNotEmpty && row.text.isNotEmpty)
          .toList();
    } on DioException catch (error) {
      final parsed = mapDioError(error);
      if (parsed.code == 'GEO_GEOCODING_NOT_CONFIGURED') {
        throw const GeocodingNotConfiguredException();
      }
      throw parsed;
    }
  }

  Future<PlaceDetails> placeDetails({
    required String placeId,
    String language = 'fr',
    String? sessionToken,
  }) async {
    try {
      final token = sessionToken?.trim();
      final response = await _dio.get<Map<String, dynamic>>(
        ApiEndpoints.geoPlacesDetailsPath,
        queryParameters: {
          'placeId': placeId,
          'language': language,
          if (token != null && token.isNotEmpty) 'sessionToken': token,
        },
      );
      final data = response.data;
      final lat = (data?['latitude'] as num?)?.toDouble();
      final lng = (data?['longitude'] as num?)?.toDouble();
      if (lat == null || lng == null) {
        throw const ApiException(
          'Place details did not include a usable point',
          code: 'GEO_LOCATION_INVALID',
        );
      }
      final formatted = data?['formattedAddress']?.toString().trim();
      return PlaceDetails(
        placeId: data?['placeId']?.toString() ?? placeId,
        latitude: lat,
        longitude: lng,
        formattedAddress: formatted == null || formatted.isEmpty
            ? null
            : formatted,
      );
    } on DioException catch (error) {
      final parsed = mapDioError(error);
      if (parsed.code == 'GEO_GEOCODING_NOT_CONFIGURED') {
        throw const GeocodingNotConfiguredException();
      }
      throw parsed;
    }
  }

  Future<String?> reverseGeocode({
    required double latitude,
    required double longitude,
    String language = 'fr',
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ApiEndpoints.geoReverseGeocodePath,
        queryParameters: {
          'latitude': latitude,
          'longitude': longitude,
          'language': language,
        },
      );
      final value = response.data?['formattedAddress']?.toString().trim();
      if (value == null || value.isEmpty) {
        return null;
      }
      return value;
    } on DioException catch (error) {
      final parsed = mapDioError(error);
      if (parsed.code == 'GEO_GEOCODING_NOT_CONFIGURED') {
        throw const GeocodingNotConfiguredException();
      }
      throw parsed;
    }
  }

  /// Road route via Nest Geoapify proxy. Server key never leaves the backend.
  Future<RouteGeometry> routeDrive({
    required double fromLatitude,
    required double fromLongitude,
    required double toLatitude,
    required double toLongitude,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        ApiEndpoints.geoRoutingPath,
        queryParameters: {
          'fromLatitude': fromLatitude,
          'fromLongitude': fromLongitude,
          'toLatitude': toLatitude,
          'toLongitude': toLongitude,
        },
      );
      final data = response.data;
      final raw = data?['coordinates'];
      final coords = <RouteCoordinate>[];
      if (raw is List) {
        for (final row in raw) {
          if (row is! Map) continue;
          final lat = (row['latitude'] as num?)?.toDouble();
          final lng = (row['longitude'] as num?)?.toDouble();
          if (lat == null || lng == null) continue;
          coords.add(RouteCoordinate(latitude: lat, longitude: lng));
        }
      }
      return RouteGeometry(
        configured: data?['configured'] == true,
        distanceMeters: (data?['distanceMeters'] as num?)?.toDouble(),
        durationSeconds: (data?['durationSeconds'] as num?)?.toDouble(),
        coordinates: coords,
      );
    } on DioException catch (error) {
      final parsed = mapDioError(error);
      if (parsed.code == 'GEO_ROUTING_NOT_CONFIGURED') {
        throw const RoutingNotConfiguredException();
      }
      if (parsed.code == 'GEO_GEOCODING_NOT_CONFIGURED') {
        throw const GeocodingNotConfiguredException();
      }
      throw parsed;
    }
  }
}

class RouteCoordinate {
  const RouteCoordinate({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

class RouteGeometry {
  const RouteGeometry({
    required this.configured,
    required this.coordinates,
    this.distanceMeters,
    this.durationSeconds,
  });

  final bool configured;
  final double? distanceMeters;
  final double? durationSeconds;
  final List<RouteCoordinate> coordinates;
}

class GeocodingNotConfiguredException extends ApiException {
  const GeocodingNotConfiguredException()
    : super(
        'Address search is not configured',
        code: 'GEO_GEOCODING_NOT_CONFIGURED',
      );
}

class RoutingNotConfiguredException extends ApiException {
  const RoutingNotConfiguredException()
    : super(
        'Road routing is not configured',
        code: 'GEO_ROUTING_NOT_CONFIGURED',
      );
}
