import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/trip/trip_record.dart';
import 'package:muslim_traveller/trip/trip_session.dart';
import 'package:muslim_traveller/trip/trip_store.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'trip_fixtures.dart';

void main() {
  late DateTime clock;
  late TripStore store;
  late TripRecord trip;
  late TripSession s;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    clock = t0;
    store = await TripStore.load();
    trip = TripRecord.fromPlan(
      fixturePlan(),
      home,
      away,
      id: 'a',
      startedAt: t0,
    );
    s = TripSession(
      trip,
      store,
      margin: const Duration(minutes: 15),
      now: () => clock,
    );
  });

  // metres east of the equator origin, as longitude
  double lng(double m) => m / 111195;

  test('progress_along_leg', () {
    final l = trip.legs[0]; // ~11.1 km
    final mid = LatLng(0, l.points.last.lng / 2);
    clock = t0.add(const Duration(minutes: 5));
    s.onPosition(mid, 20);
    final half = l.distanceMeters / 2;
    expect(s.progress!.doneMeters, closeTo(half, 50));
    expect(s.progress!.remainingMeters, closeTo(half, 50));
    final speed =
        l.distanceMeters /
        l.plannedArrival.difference(l.plannedStart).inSeconds;
    expect(
      s.progress!.eta.difference(clock).inSeconds,
      closeTo(s.progress!.remainingMeters / speed, 2),
    );
  });

  test('auto_arrival_after_60s_slow_within_150m', () async {
    final to = trip.legs[0].to;
    final near = LatLng(0, to.lng - lng(100));
    s.onPosition(near, 1.0);
    clock = t0.add(const Duration(seconds: 30));
    s.onPosition(near, 1.0);
    expect(trip.legs[0].actualArrival, isNull);
    clock = t0.add(const Duration(seconds: 61));
    s.onPosition(near, 1.0);
    expect(trip.legs[0].actualArrival, clock);
    await Future<void>.delayed(Duration.zero);
    expect((await TripStore.load()).active!.legs[0].actualArrival, clock);
  });

  test('auto_arrival_never_at_200m', () {
    final far = LatLng(0, trip.legs[0].to.lng - lng(200));
    s.onPosition(far, 1.0);
    clock = t0.add(const Duration(seconds: 120));
    s.onPosition(far, 1.0);
    expect(trip.legs[0].actualArrival, isNull);
  });

  test('at_risk_when_eta_after_window_minus_margin', () {
    // leg 0 covers dhuhr, window ends 15:00
    final l = trip.legs[0];
    final p = LatLng(0, 0);
    clock = DateTime.utc(2026, 6, 1, 14, 50);
    // at origin: eta = now + full duration
    s.onPosition(p, 20);
    final dur = l.plannedArrival.difference(l.plannedStart);
    expect(s.progress!.eta, clock.add(dur));
    // 14:50 + ~11 min is after 14:45
    expect(s.atRisk, Prayer.dhuhr);
    clock = DateTime.utc(2026, 6, 1, 14, 20);
    s.onPosition(p, 20);
    expect(s.atRisk, isNull);
  });

  test('replan_request_reached_counts_as_done', () async {
    await s.arrived();
    await s.startJourney(); // left mosque 1
    final r = s.replanRequest(const LatLng(0, 0.2));
    expect(r.origin.lng, 0.2);
    expect(r.departure, clock);
    expect(r.alreadyPrayed, {Prayer.dhuhr});
    expect(r.userStops.map((e) => e.name), ['tea']);
    expect(r.userStops.single.userAdded, isTrue);
    expect(r.userStops.single.type, StopType.tea);
    expect(r.userStops.single.dwell, const Duration(minutes: 15));
  });

  test('continue_with_keeps_completed_legs', () async {
    await s.arrived();
    await s.startJourney();
    final before = trip.legs[0].toJson();
    final plan = fixturePlan();
    await s.continueWith(plan);
    expect(trip.legs.length, 1 + 4);
    expect(trip.legs[0].toJson(), before);
    expect(trip.legs.skip(1).map((l) => l.name), [
      ...plan.stops.map((x) => x.name),
      'Away',
    ]);
    expect((await TripStore.load()).active!.legs.length, 5);
  });

  test('continue_to_destination', () async {
    await s.arrived();
    await s.startJourney();
    await s.continueToDestination();
    expect(trip.legs.length, 2);
    expect(trip.legs.last.type, isNull);
    expect(trip.legs.last.name, 'Away');
  });

  test('arriving_at_destination_completes', () async {
    trip.current = 3;
    clock = t0.add(const Duration(hours: 3));
    await s.arrived();
    expect(trip.completed, isTrue);
    expect(trip.endedAt, clock);
    expect(s.finished, isTrue);
    expect(store.active, isNull);
  });

  test('end_trip', () async {
    await s.endTrip();
    expect(trip.completed, isFalse);
    expect(trip.endedAt, clock);
    expect(store.active, isNull);
  });
}
