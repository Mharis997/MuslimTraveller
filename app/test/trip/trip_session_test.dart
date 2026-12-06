import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/trip/trip_record.dart';
import 'package:muslim_traveller/trip/trip_session.dart';
import 'package:muslim_traveller/trip/trip_store.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'trip_fixtures.dart';

Matcher closeTo14(int m) => predicate<DateTime>(
  (d) => d.difference(DateTime.utc(2026, 6, 1, 14, m)).inSeconds.abs() <= 2,
  'eta about 14:$m',
);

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
    // leg 0 covers dhuhr, window ends 15:00, margin 15 min; at the origin
    // eta = now + the leg's planned duration.
    final l = trip.legs[0];
    final dur = l.plannedArrival.difference(l.plannedStart);
    const origin = LatLng(0, 0);
    clock = DateTime.utc(2026, 6, 1, 14, 50).subtract(dur);
    s.onPosition(origin, 20);
    expect(s.progress!.eta, closeTo14(50));
    expect(s.atRisk, Prayer.dhuhr);
    clock = DateTime.utc(2026, 6, 1, 14, 40).subtract(dur);
    s.onPosition(origin, 20);
    expect(s.progress!.eta, closeTo14(40));
    expect(s.atRisk, isNull);
  });

  test('replan_request_reached_counts_as_done', () async {
    await s.arrived();
    await s.startJourney(); // left mosque 1
    final r = s.replanRequest(const LatLng(0, 0.2));
    expect(r.origin.lng, 0.2);
    expect(r.departure, clock);
    expect(r.alreadyPrayed, {Prayer.fajr, Prayer.dhuhr});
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

  test('replan_ignores_windows_that_ended', () async {
    await s.arrived();
    await s.startJourney();
    clock = t0.add(const Duration(days: 1)); // yesterday's windows are over
    expect(s.replanRequest(const LatLng(0, 0.2)).alreadyPrayed, isEmpty);
  });

  test('replan_while_parked_at_reached_mosque', () async {
    await s.arrived(); // parked at m1, not departed
    final r = s.replanRequest(const LatLng(0, 0.1));
    expect(r.alreadyPrayed, contains(Prayer.dhuhr));
    expect(r.userStops.map((e) => e.name), ['tea']);
    final arrival = trip.legs[0].actualArrival;
    clock = t0.add(const Duration(minutes: 20));
    await s.continueWith(fixturePlan());
    expect(trip.legs.length, 1 + 4);
    expect(trip.legs[0].actualArrival, arrival);
    expect(trip.legs[0].actualDeparture, clock);
    expect(trip.current, 1);
    expect(trip.legs[1].name, 'm1');
  });

  test('continue_to_destination_geometry', () async {
    await s.arrived();
    await s.startJourney(); // now driving to tea
    final oldDest = trip.legs.last;
    await s.continueToDestination();
    final d = trip.legs[1];
    expect(trip.legs.length, 2);
    expect(d.plannedStart, trip.legs[1].plannedStart);
    expect(
      d.plannedArrival,
      oldDest.plannedArrival.subtract(const Duration(minutes: 30)),
    );
    // before the old last stop (lng 0.5), on the dropped m2 leg
    const here = LatLng(0, 0.4);
    clock = t0;
    s.onPosition(here, 20);
    final truth = distanceMeters(here, const LatLng(0, 0.9));
    expect(s.progress!.remainingMeters, closeTo(truth, 50));
  });

  test('start_journey_on_destination_is_noop', () async {
    trip.current = 3;
    await s.startJourney();
    expect(trip.current, 3);
    expect(trip.legs[3].actualDeparture, isNull);
  });

  test('non_qualifying_fix_resets_timer', () async {
    final near = LatLng(0, trip.legs[0].to.lng - lng(100));
    final fast = near;
    s.onPosition(near, 1.0); // t0
    clock = t0.add(const Duration(seconds: 30));
    s.onPosition(near, 1.0);
    clock = t0.add(const Duration(seconds: 40));
    s.onPosition(fast, 10.0); // resets
    clock = t0.add(const Duration(seconds: 50));
    s.onPosition(near, 1.0); // new first qualifying fix
    clock = t0.add(const Duration(seconds: 61));
    s.onPosition(near, 1.0);
    expect(trip.legs[0].actualArrival, isNull);
    clock = t0.add(const Duration(seconds: 111));
    s.onPosition(near, 1.0);
    expect(trip.legs[0].actualArrival, clock);
  });
}
