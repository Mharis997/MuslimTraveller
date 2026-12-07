import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/trip/trip_controller.dart';
import 'package:muslim_traveller/trip/trip_record.dart';
import 'package:muslim_traveller/trip/trip_store.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes.dart';
import 'trip_fixtures.dart';

TripRecord rec() => TripRecord.fromPlan(
  fixturePlan(),
  home,
  away,
  fixtureSettings,
  id: 'a',
  startedAt: t0,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('from_plan_builds_legs', () {
    final p = fixturePlan(), t = rec();
    expect(t.legs.length, 4);
    expect(t.legs[0].type, StopType.mosque);
    expect(t.legs[0].covers, [Prayer.dhuhr]);
    expect(
      t.legs[0].deadline,
      DateTime.utc(2026, 6, 1, 14, 40),
    ); // 15:00 - 20 min dwell
    expect(t.legs[0].latestArrival, [DateTime.utc(2026, 6, 1, 14, 40)]);
    expect(t.legs[3].latestArrival, [
      DateTime.utc(2026, 6, 1, 19, 45),
    ]); // 20:00 - margin
    expect(t.legs[0].coversUntil, [DateTime.utc(2026, 6, 1, 15)]);
    expect(t.prayed.map((w) => (w.prayer, w.end)), [
      (Prayer.fajr, DateTime.utc(2026, 6, 1, 11)),
    ]);
    expect(t.legs[0].plannedArrival, p.timeline.arrivalAt(0));
    expect(t.legs[0].plannedDeparture, p.timeline.departureFrom(0));
    expect(t.legs[0].plannedStart, t0);
    expect(t.legs[1].covers, isEmpty);
    expect(t.legs[1].deadline, isNull);
    expect(t.legs[3].type, isNull);
    expect(t.legs[3].covers, [Prayer.maghrib]);
    expect(t.legs[3].plannedArrival, p.timeline.arrival);
    expect(t.legs[3].plannedDeparture, isNull);
  });

  test('destination_leg_goes_to_the_destination', () {
    // The route may end on the road, short of the place itself.
    const there = NamedPlace('Away', LatLng(0.002, 0.9));
    final t = TripRecord.fromPlan(
      fixturePlan(),
      home,
      there,
      fixtureSettings,
      id: 'd',
      startedAt: t0,
    );
    expect(t.legs.last.to.lat, 0.002);
  });

  test('json_round_trip', () {
    final t = rec()
      ..current = 2
      ..endedAt = DateTime.utc(2026, 6, 1, 13);
    t.legs[0].actualArrival = DateTime.utc(2026, 6, 1, 10, 20);
    t.legs[0].actualDeparture = DateTime.utc(2026, 6, 1, 10, 40);
    final u = TripRecord.fromJson(t.toJson());
    expect(u.toJson(), t.toJson());
    expect(u.current, 2);
    expect(u.legs[0].actualDeparture, t.legs[0].actualDeparture);
    expect(u.legs[0].type, StopType.mosque);
    expect(u.origin.name, 'Home');
    expect(u.prayed.single.prayer, Prayer.fajr);
    expect(u.legs[0].coversUntil, t.legs[0].coversUntil);
  });

  test('active_trip_survives_reload', () async {
    final store = await TripStore.load();
    final t = rec()..current = 1;
    t.legs[0].actualArrival = DateTime.utc(2026, 6, 1, 10, 20);
    await store.save(t);
    final again = await TripStore.load();
    expect(again.active!.current, 1);
    expect(again.active!.legs[0].actualArrival, t.legs[0].actualArrival);
    t.endedAt = DateTime.utc(2026, 6, 1, 12);
    await store.save(t);
    final ended = await TripStore.load();
    expect(ended.active, isNull);
    expect(ended.history.length, 1);
  });

  test('from_plan_with_real_planner', () async {
    LatLng along(double f) => LatLng(24.86 + 2.25 * f, 67.01);
    final settings = defaultSettings(countryIso2: 'PK', madhab: Madhab2.hanafi);
    final places = FakePlaces()
      ..along['mosque'] = [
        PlaceCandidate(placeId: 'M1', name: 'M1', location: along(0.28)),
      ]
      ..nearby = [
        PlaceCandidate(placeId: 'Near', name: 'Near', location: along(0.95)),
      ];
    final now = DateTime.utc(2026, 6, 1, 8);
    final windows = FixedWindowSource([
      PrayerWindow(
        Prayer.asr,
        DateTime.utc(2026, 6, 1, 9),
        DateTime.utc(2026, 6, 1, 10, 30),
      ),
    ]);
    final r =
        await TripPlanner(
          FakeRoutes(),
          places,
          windows,
          settings,
          now: () => now,
        ).plan(
          TripRequest(origin: along(0), destination: along(1), departure: now),
        );
    final plan = r as Planned;
    final t = TripRecord.fromPlan(
      plan,
      NamedPlace('A', along(0)),
      NamedPlace('B', along(1)),
      settings,
      id: 'r',
      startedAt: now,
    );
    expect(t.legs.length, plan.stops.length + 1);
    expect(t.legs.first.covers, [Prayer.asr]);
    expect(t.legs.first.deadline, DateTime.utc(2026, 6, 1, 10, 10));
    expect(t.legs.last.type, isNull);
  });

  test('store_keeps_newest_20_ended_trips', () async {
    final store = await TripStore.load();
    TripRecord at(int i) => TripRecord.fromPlan(
      fixturePlan(),
      home,
      away,
      fixtureSettings,
      id: 'e$i',
      startedAt: t0.add(Duration(hours: i)),
    );
    // The active trip is the oldest: it must survive pruning.
    await store.save(at(-1));
    for (var i = 0; i < 22; i++) {
      await store.save(at(i)..endedAt = t0.add(Duration(hours: i + 1)));
    }
    for (final s in [store, await TripStore.load()]) {
      expect(s.active!.id, 'e-1');
      expect(s.history.length, 21);
      expect(s.history.map((t) => t.id), isNot(contains('e0')));
      expect(s.history.map((t) => t.id), isNot(contains('e1')));
      expect(s.history.first.id, 'e21');
    }
  });

  test('store_tolerates_corrupt_json', () async {
    SharedPreferences.setMockInitialValues({
      'trips': 'not json',
      'activeTrip': 'a',
    });
    var s = await TripStore.load();
    expect(s.history, isEmpty);
    expect(s.active, isNull);
    SharedPreferences.setMockInitialValues({
      'trips': '[{"id":"a"}]',
      'activeTrip': 'a',
    });
    s = await TripStore.load();
    expect(s.history, isEmpty);
    expect(s.active, isNull);
    expect(
      (await SharedPreferences.getInstance()).getString('trips'),
      '[{"id":"a"}]',
    );
    // A trip saved before legs had latestArrival.
    final old = rec().toJson();
    for (final l in old['legs'] as List) {
      (l as Map).remove('latestArrival');
    }
    SharedPreferences.setMockInitialValues({
      'trips': jsonEncode([old]),
      'activeTrip': 'a',
    });
    s = await TripStore.load();
    expect(s.active, isNull);
  });
}
