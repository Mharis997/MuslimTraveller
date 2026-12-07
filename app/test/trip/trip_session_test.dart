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
      fixtureSettings,
      id: 'a',
      startedAt: t0,
    );
    s = TripSession(trip, store, now: () => clock);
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

  test('auto_arrival_needs_below_5_kmh', () {
    final near = LatLng(0, trip.legs[0].to.lng - lng(100));
    s.onPosition(near, 1.5); // 5.4 km/h
    clock = t0.add(const Duration(seconds: 61));
    s.onPosition(near, 1.5);
    expect(trip.legs[0].actualArrival, isNull);
    s.onPosition(near, 1.3); // 4.7 km/h: the 60 s start now
    clock = t0.add(const Duration(seconds: 122));
    s.onPosition(near, 1.3);
    expect(trip.legs[0].actualArrival, clock);
  });

  test('at_risk_looks_at_next_prayer_stop', () async {
    // Driving to tea; m2 (Asr, ends 18:00, dwell 20) is the leg after.
    await s.arrived();
    await s.startJourney();
    // At the tea leg's start, m2 is reached lead after now.
    final lead = trip.legs[2].plannedArrival.difference(
      trip.legs[1].plannedStart,
    );
    final deadline = DateTime.utc(2026, 6, 1, 17, 40);
    clock = deadline.subtract(lead).add(const Duration(minutes: 5));
    s.onPosition(const LatLng(0, 0.1), 20);
    expect(s.atRisk, Prayer.asr);
    clock = deadline.subtract(lead).subtract(const Duration(minutes: 5));
    s.onPosition(const LatLng(0, 0.1), 20);
    expect(s.atRisk, isNull);
  });

  test('no_risk_while_parked_at_reached_stop', () async {
    clock = DateTime.utc(2026, 6, 1, 17, 50); // past every deadline
    s.onPosition(trip.legs[0].to, 20);
    expect(s.atRisk, isNotNull);
    await s.arrived();
    expect(s.atRisk, isNull);
  });

  test('auto_arrival_never_at_200m', () {
    final far = LatLng(0, trip.legs[0].to.lng - lng(200));
    s.onPosition(far, 1.0);
    clock = t0.add(const Duration(seconds: 120));
    s.onPosition(far, 1.0);
    expect(trip.legs[0].actualArrival, isNull);
  });

  test('at_risk_when_eta_after_latest_arrival', () {
    // leg 0 covers dhuhr, window ends 15:00, prayer dwell 20 min; at the origin
    // eta = now + the leg's planned duration.
    final l = trip.legs[0];
    final dur = l.plannedArrival.difference(l.plannedStart);
    const origin = LatLng(0, 0);
    clock = DateTime.utc(2026, 6, 1, 14, 45).subtract(dur);
    s.onPosition(origin, 20);
    expect(s.progress!.eta, closeTo14(45));
    expect(s.atRisk, Prayer.dhuhr);
    clock = DateTime.utc(2026, 6, 1, 14, 35).subtract(dur);
    s.onPosition(origin, 20);
    expect(s.progress!.eta, closeTo14(35));
    expect(s.atRisk, isNull);
  });

  test('takhir_stop_is_not_at_risk_and_shows_isha_deadline', () async {
    final plan = await takhirPlan();
    final k = TripRecord.fromPlan(
      plan,
      takhirFrom,
      takhirTo,
      takhirSettings,
      id: 'k',
      startedAt: takhirStart,
    );
    clock = takhirStart;
    final ks = TripSession(k, store, now: () => clock);
    ks.onPosition(takhirFrom.location, 20); // on plan: M at about 16:40
    expect(ks.atRisk, isNull);
    // Both prayers until Isha's end (23:00) minus the combined dwell.
    expect(ks.leg.deadline, DateTime.utc(2026, 6, 1, 22, 35));
    clock = DateTime.utc(2026, 6, 1, 22, 30);
    ks.onPosition(takhirFrom.location, 20); // still at A: M is ~40 min away
    expect(ks.atRisk, isNotNull);
  });

  test('single_prayer_warns_before_report_would_say_late', () {
    // Dhuhr ends 15:00, prayer dwell 20: arriving 14:42 is Late, so warn.
    final l = trip.legs[0];
    final dur = l.plannedArrival.difference(l.plannedStart);
    clock = DateTime.utc(2026, 6, 1, 14, 42).subtract(dur);
    s.onPosition(const LatLng(0, 0), 20);
    expect(s.atRisk, Prayer.dhuhr);
  });

  test('eta_moves_on_without_new_fixes', () {
    final l = trip.legs[0];
    final dur = l.plannedArrival.difference(l.plannedStart);
    clock = DateTime.utc(2026, 6, 1, 14, 30).subtract(dur);
    s.onPosition(const LatLng(0, 0), 20); // eta 14:30, before 14:40
    expect(s.atRisk, isNull);
    clock = clock.add(const Duration(minutes: 10)); // stuck, no new fix
    expect(s.progress!.eta, closeTo14(40));
    clock = clock.add(const Duration(minutes: 1));
    expect(s.atRisk, Prayer.dhuhr);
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
    await s.continueWith(plan, fixtureSettings);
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
    await s.startJourney(); // driving to tea; m2 still ahead
    final teaLeg = trip.legs[1].toJson();
    await s.continueToDestination();
    // The unreached tea break stays; m2 is dropped into the destination leg.
    expect(trip.legs.skip(1).map((l) => l.name), ['tea', 'Away']);
    expect(trip.legs[1].toJson(), teaLeg);
    final d = trip.legs.last;
    expect(d.type, isNull);
    expect(d.covers, isEmpty);
    expect(d.points.map((p) => p.lng), [0.3, 0.5, 0.9]); // no duplicate join
    expect(
      d.distanceMeters,
      fixturePlan().route.legs
          .skip(2)
          .fold<int>(0, (a, l) => a + l.distanceMeters),
    );
  });

  test('continue_to_destination_without_user_stops', () async {
    await s.arrived();
    await s.startJourney();
    await s.arrived();
    await s.startJourney(); // left tea, driving to m2
    await s.continueToDestination();
    expect(trip.legs.skip(2).map((l) => l.name), ['Away']);
    expect(trip.legs.last.points.map((p) => p.lng), [0.3, 0.5, 0.9]);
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
    await s.continueWith(fixturePlan(), fixtureSettings);
    expect(trip.legs.length, 1 + 4);
    expect(trip.legs[0].actualArrival, arrival);
    expect(trip.legs[0].actualDeparture, clock);
    expect(trip.current, 1);
    expect(trip.legs[1].name, 'm1');
  });

  test('continue_to_destination_geometry', () async {
    await s.arrived();
    await s.startJourney(); // now driving to tea
    final oldDest = trip.legs.last, oldM2 = trip.legs[2];
    await s.continueToDestination();
    final d = trip.legs[2];
    expect(trip.legs.length, 3);
    expect(d.plannedStart, oldM2.plannedStart); // tea's departure
    expect(
      d.plannedArrival,
      oldDest.plannedArrival.subtract(const Duration(minutes: 15)),
    );
    await s.arrived();
    await s.startJourney(); // left tea, on the merged leg
    // before the old last stop (lng 0.5), on the dropped m2 leg
    const here = LatLng(0, 0.4);
    s.onPosition(here, 20);
    final truth = distanceMeters(here, const LatLng(0, 0.9));
    expect(s.progress!.remainingMeters, closeTo(truth, 50));
  });

  test('continue_to_destination_shifts_later_legs', () async {
    // Unreached m1 is dropped ahead of tea: tea and everything after it move
    // earlier by m1's dwell; m2's is dropped too.
    final oldTea = trip.legs[1], oldDest = trip.legs[3];
    await s.continueToDestination();
    expect(trip.legs.map((l) => l.name), ['tea', 'Away']);
    final tea = trip.legs[0];
    expect(tea.plannedStart, t0);
    expect(tea.points.map((p) => p.lng), [0.0, 0.1, 0.3]);
    const dwell = Duration(minutes: 15);
    expect(tea.plannedArrival, oldTea.plannedArrival.subtract(dwell));
    expect(tea.plannedDeparture, oldTea.plannedDeparture!.subtract(dwell));
    expect(trip.legs[1].plannedStart, tea.plannedDeparture);
    expect(
      trip.legs[1].plannedArrival,
      oldDest.plannedArrival.subtract(dwell * 2),
    );
  });

  test('start_journey_needs_arrival', () async {
    await s.startJourney();
    expect(trip.current, 0);
    expect(trip.legs[0].actualDeparture, isNull);
  });

  test('auto_arrival_save_failure_is_reported_not_thrown', () async {
    final f = TripSession(trip, _FailingStore(), now: () => clock);
    final near = LatLng(0, trip.legs[0].to.lng - lng(100));
    f.onPosition(near, 1.0);
    clock = t0.add(const Duration(seconds: 61));
    f.onPosition(near, 1.0);
    await Future<void>.delayed(Duration.zero);
    expect(trip.legs[0].actualArrival, clock);
    expect(f.saveFailed, isTrue);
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

/// A store that cannot save (storage full or blocked).
class _FailingStore implements TripStore {
  @override
  Future<void> save(TripRecord t) async => throw Exception('quota');

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
