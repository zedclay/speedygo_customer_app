import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:speedygo_customer_app/core/constants/app_strings.dart';
import 'package:speedygo_customer_app/features/addresses/data/geo_api.dart';
import 'package:speedygo_customer_app/features/addresses/data/map_config.dart';
import 'package:speedygo_customer_app/features/addresses/presentation/location_picker_screen.dart';
import 'package:speedygo_customer_app/features/orders/data/tracking_models.dart';

/// Live driver marker + Geoapify road polyline on Google Maps (Suivi).
///
/// Route refresh policy (UAT): destination change, origin move ≥55 m,
/// or off-route ≥90 m — not on every GPS tick.
class TrackingLiveMap extends ConsumerStatefulWidget {
  const TrackingLiveMap({
    super.key,
    required this.driverLatitude,
    required this.driverLongitude,
    required this.dropoffLatitude,
    required this.dropoffLongitude,
    this.recordedAt,
    this.enabled = true,
  });

  final double driverLatitude;
  final double driverLongitude;
  final double dropoffLatitude;
  final double dropoffLongitude;
  final String? recordedAt;
  final bool enabled;

  @override
  ConsumerState<TrackingLiveMap> createState() => _TrackingLiveMapState();
}

class _TrackingLiveMapState extends ConsumerState<TrackingLiveMap> {
  static const _originRefreshMeters = 55.0;
  static const _offRouteMeters = 90.0;

  GoogleMapController? _map;
  List<LatLng> _route = const [];
  LatLng? _routeOrigin;
  LatLng? _routeDest;
  bool _routeBusy = false;
  String? _routeError;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeRefreshRoute());
  }

  @override
  void didUpdateWidget(covariant TrackingLiveMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) {
      return;
    }
    final moved = oldWidget.driverLatitude != widget.driverLatitude ||
        oldWidget.driverLongitude != widget.driverLongitude ||
        oldWidget.dropoffLatitude != widget.dropoffLatitude ||
        oldWidget.dropoffLongitude != widget.dropoffLongitude;
    if (moved) {
      unawaited(_maybeRefreshRoute());
      unawaited(_followDriver());
    }
  }

  @override
  void dispose() {
    _map = null;
    super.dispose();
  }

  Future<void> _followDriver() async {
    final map = _map;
    if (map == null) {
      return;
    }
    try {
      await map.animateCamera(
        CameraUpdate.newLatLng(
          LatLng(widget.driverLatitude, widget.driverLongitude),
        ),
      );
    } catch (_) {}
  }

  bool _needsRouteRefresh() {
    final origin = LatLng(widget.driverLatitude, widget.driverLongitude);
    final dest = LatLng(widget.dropoffLatitude, widget.dropoffLongitude);
    if (_route.isEmpty || _routeOrigin == null || _routeDest == null) {
      return true;
    }
    if (_haversineMeters(_routeDest!, dest) > 5) {
      return true;
    }
    if (_haversineMeters(_routeOrigin!, origin) >= _originRefreshMeters) {
      return true;
    }
    if (_minDistanceToPolylineMeters(origin, _route) >= _offRouteMeters) {
      return true;
    }
    return false;
  }

  Future<void> _maybeRefreshRoute() async {
    if (!widget.enabled || _routeBusy) {
      return;
    }
    if (!_needsRouteRefresh()) {
      return;
    }
    final generation = ++_generation;
    setState(() {
      _routeBusy = true;
      _routeError = null;
    });
    // ignore: avoid_print
    print(
      'IN_MAPS_ROUTE:start from=${widget.driverLatitude},${widget.driverLongitude} '
      'to=${widget.dropoffLatitude},${widget.dropoffLongitude}',
    );
    try {
      final geo = ref.read(geoClientProvider);
      final result = await geo.routeDrive(
        fromLatitude: widget.driverLatitude,
        fromLongitude: widget.driverLongitude,
        toLatitude: widget.dropoffLatitude,
        toLongitude: widget.dropoffLongitude,
      );
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _routeBusy = false;
        _route = result.coordinates
            .map((c) => LatLng(c.latitude, c.longitude))
            .toList(growable: false);
        _routeOrigin = LatLng(widget.driverLatitude, widget.driverLongitude);
        _routeDest = LatLng(widget.dropoffLatitude, widget.dropoffLongitude);
        _routeError = _route.isEmpty ? AppStrings.trackingRouteUnavailable : null;
      });
      // ignore: avoid_print
      print(
        'IN_MAPS_ROUTE:done configured=${result.configured} '
        'points=${_route.length} error=$_routeError',
      );
    } on GeocodingNotConfiguredException catch (e) {
      if (!mounted || generation != _generation) {
        return;
      }
      // ignore: avoid_print
      print('IN_MAPS_ROUTE:fail geocoding_not_configured $e');
      setState(() {
        _routeBusy = false;
        _routeError = AppStrings.trackingRouteUnavailable;
      });
    } on RoutingNotConfiguredException catch (e) {
      if (!mounted || generation != _generation) {
        return;
      }
      // ignore: avoid_print
      print('IN_MAPS_ROUTE:fail routing_not_configured $e');
      setState(() {
        _routeBusy = false;
        _routeError = AppStrings.trackingRouteUnavailable;
      });
    } catch (e) {
      if (!mounted || generation != _generation) {
        return;
      }
      // ignore: avoid_print
      print('IN_MAPS_ROUTE:fail $e');
      setState(() {
        _routeBusy = false;
        _routeError = AppStrings.trackingRouteUnavailable;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!CustomerMapConfig.hasNativeMapsSdkKey) {
      return DecoratedBox(
        key: const Key('tracking-live-map-unavailable'),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(AppStrings.trackingMapUnavailable),
        ),
      );
    }

    final driver = LatLng(widget.driverLatitude, widget.driverLongitude);
    final dropoff = LatLng(widget.dropoffLatitude, widget.dropoffLongitude);
    final markers = <Marker>{
      Marker(
        markerId: const MarkerId('driver'),
        position: driver,
        infoWindow: InfoWindow(title: AppStrings.trackingDriverIdLabel),
      ),
      Marker(
        markerId: const MarkerId('dropoff'),
        position: dropoff,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
      ),
    };
    final polylines = <Polyline>{
      if (_route.length >= 2)
        Polyline(
          polylineId: const PolylineId('route'),
          points: _route,
          width: 5,
          color: Theme.of(context).colorScheme.primary,
        ),
    };

    return Column(
      key: const Key('tracking-live-map'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 240,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: GoogleMap(
              initialCameraPosition: CameraPosition(target: driver, zoom: 14),
              markers: markers,
              polylines: polylines,
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
              onMapCreated: (controller) {
                _map = controller;
                unawaited(_maybeRefreshRoute());
              },
            ),
          ),
        ),
        if (_route.length >= 2)
          const SizedBox.shrink(key: Key('tracking-route-ready')),
        if (_routeBusy)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        if (_routeError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _routeError!,
              key: const Key('tracking-route-unavailable'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '${widget.driverLatitude.toStringAsFixed(5)},'
            '${widget.driverLongitude.toStringAsFixed(5)}',
            key: const Key('tracking-driver-marker-coord'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (widget.recordedAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${AppStrings.trackingRecordedAtLabel} · ${widget.recordedAt}',
              key: const Key('tracking-coordinates'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

double _haversineMeters(LatLng a, LatLng b) {
  const earth = 6371000.0;
  final dLat = _rad(b.latitude - a.latitude);
  final dLon = _rad(b.longitude - a.longitude);
  final lat1 = _rad(a.latitude);
  final lat2 = _rad(b.latitude);
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1) * math.cos(lat2) * math.sin(dLon / 2) * math.sin(dLon / 2);
  return 2 * earth * math.asin(math.min(1, math.sqrt(h)));
}

double _rad(double deg) => deg * math.pi / 180;

double _minDistanceToPolylineMeters(LatLng point, List<LatLng> line) {
  if (line.isEmpty) {
    return double.infinity;
  }
  var min = double.infinity;
  for (var i = 0; i < line.length - 1; i++) {
    final d = _distancePointToSegmentMeters(point, line[i], line[i + 1]);
    if (d < min) {
      min = d;
    }
  }
  if (line.length == 1) {
    return _haversineMeters(point, line.first);
  }
  return min;
}

double _distancePointToSegmentMeters(LatLng p, LatLng a, LatLng b) {
  // Equirectangular local projection around segment midpoint.
  final midLat = (a.latitude + b.latitude) / 2;
  final cosLat = math.cos(_rad(midLat));
  final ax = a.longitude * cosLat;
  final ay = a.latitude;
  final bx = b.longitude * cosLat;
  final by = b.latitude;
  final px = p.longitude * cosLat;
  final py = p.latitude;
  final dx = bx - ax;
  final dy = by - ay;
  if (dx == 0 && dy == 0) {
    return _haversineMeters(p, a);
  }
  var t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy);
  t = t.clamp(0.0, 1.0);
  final cx = ax + t * dx;
  final cy = ay + t * dy;
  return _haversineMeters(p, LatLng(cy, cx / cosLat));
}
