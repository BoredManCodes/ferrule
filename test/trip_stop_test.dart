import 'package:ferrule/core/services/location_service.dart';
import 'package:ferrule/features/trips/active_trip.dart';
import 'package:ferrule/features/trips/active_trip_screen.dart';
import 'package:ferrule/features/trips/trip_form_data.dart';
import 'package:ferrule/features/trips/trip_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Trip extends ActiveTripController {
  _Trip(this.trip);
  final ActiveTrip trip;

  @override
  Future<ActiveTrip?> build() async => trip;

  // Clears first, then waits, so the screen rebuilds before the form opens.
  @override
  Future<ActiveTrip?> stopAndClear() async {
    state = const AsyncValue.data(null);
    await Future<void>.delayed(Duration.zero);
    return trip;
  }
}

class _Location extends LocationService {
  @override
  Future<LocationFix> currentFix() async =>
      LocationFix(lat: 1, lng: 1, capturedAt: DateTime(2026));

  @override
  Future<String> reverseGeocode(double lat, double lng) async => 'End St';

  @override
  Future<double> drivingDistanceKm({
    required double startLat,
    required double startLng,
    required double endLat,
    required double endLng,
  }) async =>
      10;
}

void main() {
  for (final gps in [true, false]) {
    testWidgets('stopping a ${gps ? 'GPS' : 'manual'} trip opens the form',
        (tester) async {
      final trip = ActiveTrip(
        isGps: gps,
        startedAt: DateTime(2026),
        startLat: 0,
        startLng: 0,
        startAddress: 'Start St',
      );
      final router = GoRouter(initialLocation: '/trips/active', routes: [
        GoRoute(path: '/trips', builder: (_, _) => const Text('trip list')),
        GoRoute(
            path: '/trips/active', builder: (_, _) => const ActiveTripScreen()),
        GoRoute(
          path: '/trips/new',
          builder: (_, s) {
            final d = s.extra as TripDraft?;
            return Text('form ${d?.source} to ${d?.destination}');
          },
        ),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          activeTripProvider.overrideWith(() => _Trip(trip)),
          locationServiceProvider.overrideWithValue(_Location()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.text('Stop trip'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('trip list'), findsNothing);
      expect(
          find.text(gps ? 'form Start St to End St' : 'form null to null'),
          findsOneWidget);
    });
  }
}
