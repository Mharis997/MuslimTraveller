import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/trip/trip_record.dart';
import 'package:muslim_traveller/trip/trip_store.dart';
import 'package:planner/planner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'trip_fixtures.dart';

TripRecord rec() =>
    TripRecord.fromPlan(fixturePlan(), home, away, id: 'a', startedAt: t0);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('from_plan_builds_legs', () {
    final p = fixturePlan(), t = rec();
    expect(t.legs.length, 4);
    expect(t.legs[0].type, StopType.mosque);
    expect(t.legs[0].covers, [Prayer.dhuhr]);
    expect(t.legs[0].windowEnd, DateTime.utc(2026, 6, 1, 15));
    expect(t.legs[0].plannedArrival, p.timeline.arrivalAt(0));
    expect(t.legs[0].plannedDeparture, p.timeline.departureFrom(0));
    expect(t.legs[0].plannedStart, t0);
    expect(t.legs[1].covers, isEmpty);
    expect(t.legs[1].windowEnd, isNull);
    expect(t.legs[3].type, isNull);
    expect(t.legs[3].covers, [Prayer.maghrib]);
    expect(t.legs[3].plannedArrival, p.timeline.arrival);
    expect(t.legs[3].plannedDeparture, isNull);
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
}
