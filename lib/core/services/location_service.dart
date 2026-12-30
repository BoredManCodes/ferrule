import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:geolocator/geolocator.dart';

/// Google Maps Platform key for looking up addresses and driving distance.
/// Set with `--dart-define-from-file=secrets.json`. Without it the app uses the
/// phone's own address lookup and straight-line distance.
const String googleMapsApiKey = String.fromEnvironment('GOOGLE_MAPS_API_KEY');

class LocationUnavailable implements Exception {
  final String message;
  LocationUnavailable(this.message);
  @override
  String toString() => message;
}

class LocationFix {
  final double lat;
  final double lng;
  final double? accuracyMeters;
  final DateTime capturedAt;
  const LocationFix({
    required this.lat,
    required this.lng,
    required this.capturedAt,
    this.accuracyMeters,
  });
}

class LocationService {
  final Dio _dio;
  final String _mapsKey;
  LocationService({Dio? dio, String mapsKey = googleMapsApiKey})
      : _dio = dio ?? Dio(),
        _mapsKey = mapsKey;

  static const _identity = MethodChannel('ferrule/app_identity');

  /// The key is locked to this app, so each request says which app it is.
  /// [fields] picks what Google sends back.
  Future<Options> _google(String fields) async {
    Map<String, String>? app;
    try {
      app = await _identity.invokeMapMethod<String, String>('get');
    } catch (_) {/* not Android */}
    return Options(
      responseType: ResponseType.json,
      validateStatus: (s) => s != null && s < 500,
      headers: {
        'X-Goog-Api-Key': _mapsKey,
        'X-Goog-FieldMask': fields,
        'X-Android-Package': ?app?['package'],
        'X-Android-Cert': ?app?['sha1'],
      },
    );
  }

  /// Requests permissions if needed and returns a single high-accuracy fix.
  /// Throws [LocationUnavailable] if services are off or permission denied.
  Future<LocationFix> currentFix() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw LocationUnavailable(
          'Location services are turned off on this device.');
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied) {
      throw LocationUnavailable(
          'Location permission denied. Enable it to track trips.');
    }
    if (perm == LocationPermission.deniedForever) {
      throw LocationUnavailable(
          'Location permission was denied permanently. Enable it in system settings.');
    }
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );
    return LocationFix(
      lat: pos.latitude,
      lng: pos.longitude,
      accuracyMeters: pos.accuracy,
      capturedAt: pos.timestamp,
    );
  }

  /// Best-effort reverse geocoding. Tries the on-device geocoder first (free),
  /// then falls back to Google's reverse-geocoding REST API. Returns a
  /// human-readable address, or just `"lat, lng"` if both fail.
  Future<String> reverseGeocode(double lat, double lng) async {
    try {
      final placemarks = await geo.placemarkFromCoordinates(lat, lng)
          .timeout(const Duration(seconds: 8));
      if (placemarks.isNotEmpty) {
        final s = _formatPlacemark(placemarks.first);
        if (s.isNotEmpty) return s;
      }
    } catch (_) {/* fall through to Google */}

    if (_mapsKey.isNotEmpty) {
      try {
        final resp = await _dio.get(
          'https://geocode.googleapis.com/v4/geocode/location/$lat,$lng',
          options: await _google('results.formattedAddress'),
        );
        if (resp.data case {'results': [{'formattedAddress': String address}, ...]}) {
          return address;
        }
      } catch (_) {/* keep falling */}
    }

    return '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
  }

  String _formatPlacemark(geo.Placemark p) {
    final parts = <String>[
      if ((p.street ?? '').trim().isNotEmpty) p.street!.trim(),
      if ((p.locality ?? '').trim().isNotEmpty) p.locality!.trim(),
      if ((p.administrativeArea ?? '').trim().isNotEmpty)
        p.administrativeArea!.trim(),
      if ((p.postalCode ?? '').trim().isNotEmpty) p.postalCode!.trim(),
    ];
    return parts.join(', ');
  }

  /// Driving distance in km between two points. Calls Google Routes
  /// first; falls back to a straight-line Haversine if Google
  /// gives no route. Always returns a non-negative value.
  Future<double> drivingDistanceKm({
    required double startLat,
    required double startLng,
    required double endLat,
    required double endLng,
  }) async {
    if (_mapsKey.isNotEmpty) {
      Map<String, Object> point(double lat, double lng) => {
            'location': {
              'latLng': {'latitude': lat, 'longitude': lng},
            },
          };
      try {
        final resp = await _dio.post(
          'https://routes.googleapis.com/directions/v2:computeRoutes',
          data: {
            'origin': point(startLat, startLng),
            'destination': point(endLat, endLng),
            'travelMode': 'DRIVE',
          },
          options: await _google('routes.distanceMeters'),
        );
        if (resp.data case {'routes': [{'distanceMeters': num meters}, ...]}) {
          return meters / 1000.0;
        }
      } catch (_) {/* fall through to haversine */}
    }

    final meters =
        Geolocator.distanceBetween(startLat, startLng, endLat, endLng);
    return meters / 1000.0;
  }
}
