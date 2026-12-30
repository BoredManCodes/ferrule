import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:ferrule/core/services/location_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Google implements HttpClientAdapter {
  _Google(this.reply, {this.status = 200});
  final Object reply;
  final int status;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return ResponseBody.fromString(jsonEncode(reply), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ferrule/app_identity');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() => messenger.setMockMethodCallHandler(
      channel, (_) async => {'package': 'com.example.app', 'sha1': 'ABCD'}));
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  LocationService service(_Google google, {String key = 'k'}) =>
      LocationService(dio: Dio()..httpClientAdapter = google, mapsKey: key);
  Future<double> distance(LocationService s) => s.drivingDistanceKm(
      startLat: 0, startLng: 0, endLat: 0, endLng: 0.01);

  test('distance comes from Google, and the request says which app it is',
      () async {
    final google = _Google({
      'routes': [
        {'distanceMeters': 10673}
      ]
    });
    expect(await distance(service(google)), 10.673);
    final headers = google.requests.single.headers;
    expect(headers['X-Goog-Api-Key'], 'k');
    expect(headers['X-Android-Package'], 'com.example.app');
    expect(headers['X-Android-Cert'], 'ABCD');
  });

  test('address comes from Google when the phone has none', () async {
    final google = _Google({
      'results': [
        {'formattedAddress': '1 Main St'},
        {'formattedAddress': 'Main St'}
      ]
    });
    expect(await service(google).reverseGeocode(1, 2), '1 Main St');
    expect(google.requests.single.uri.path, '/v4/geocode/location/1.0,2.0');
  });

  test('a refused key falls back to straight line and coordinates', () async {
    final refused = service(_Google({
      'error': {'code': 403}
    }, status: 403));
    expect(await distance(refused), closeTo(1.11, 0.01));
    expect(await refused.reverseGeocode(1, 2), '1.00000, 2.00000');
  });

  test('without a key Google is never called', () async {
    final google = _Google({});
    final s = service(google, key: '');
    expect(await distance(s), closeTo(1.11, 0.01));
    expect(await s.reverseGeocode(1, 2), '1.00000, 2.00000');
    expect(google.requests, isEmpty);
  });
}
