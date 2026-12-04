import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/google/google_api.dart';
import 'package:muslim_traveller/trip/trip_controller.dart';
import 'package:planner/planner.dart';

import '../fakes.dart';

// A 250 km drive due north from Karachi: 250 min at the fakes' 60 km/h.
LatLng along(double f) => LatLng(24.86 + 2.25 * f, 67.01);
final a = NamedPlace('A', along(0)), b = NamedPlace('B', along(1));
final t0 = DateTime.utc(2026, 6, 1, 8);
final hanafi = defaultSettings(countryIso2: 'PK', madhab: Madhab2.hanafi);
PrayerWindow w(Prayer p, int h1, int m1, int h2, int m2) => PrayerWindow(
  p,
  DateTime.utc(2026, 6, 1, h1, m1),
  DateTime.utc(2026, 6, 1, h2, m2),
);
// Asr needs a stop; Maghrib is met at the destination until a long break.
final windows = FixedWindowSource([
  w(Prayer.asr, 9, 0, 10, 30),
  w(Prayer.maghrib, 12, 0, 13, 20),
]);
PlaceCandidate mosque(String id, double f) =>
    PlaceCandidate(placeId: id, name: id, location: along(f));

/// Fixed windows so the trip's prayers don't depend on adhan.
(TripController, FakePlaces, List<int>) fixed() {
  final r = FakeRoutes(), p = FakePlaces();
  p.along['mosque'] = [mosque('M1', 0.28), mosque('M2', 0.30)];
  p.nearby = [mosque('Near', 0.95)];
  final built = [0];
  final c = TripController(
    planner: () {
      built[0]++;
      return TripPlanner(r, p, windows, hanafi, now: () => t0);
    },
    routes: r,
    places: p,
    searchText: p.search,
    settings: () => hanafi,
    now: () => t0,
  );
  c
    ..origin = a
    ..destination = b;
  return (c, p, built);
}

void main() {
  test('cannot_plan_without_origin', () async {
    final c = TripController(
      planner: () => throw StateError('unused'),
      routes: FakeRoutes(),
      places: FakePlaces(),
      searchText: FakePlaces().search,
      settings: () => hanafi,
      locate: () async => throw Exception('permission denied'),
    );
    await c.locateOrigin();
    expect(c.origin, isNull);
    expect(c.canPlan, false);
    c.destination = b;
    expect(c.canPlan, false);
    c.origin = a;
    expect(c.canPlan, true);
  });

  test('no_risk_state', () async {
    final c = fakeController()
      ..origin = a
      ..destination = NamedPlace('Near', along(0.12)); // 30 min, 06:00 PKT
    await c.plan();
    expect(c.state, isA<NoRisk>());
  });

  test('planner_error_is_failed_never_noRisk', () async {
    final (c, p, _) = fixed();
    p.error = GoogleApiException(403, 'API key not valid');
    await c.plan();
    expect(c.state, isA<Failed>());
    expect((c.state as Failed).message, contains('API key not valid'));
    expect(c.state is! NoRisk, true);
  });

  test('second_plan_has_diff_notices', () async {
    final (c, _, _) = fixed();
    await c.plan();
    expect(c.state, isA<Done>());
    c.addStop(NamedPlace('Tea', along(0.95)), StopType.tea);
    expect(c.userStops.last.dwell, const Duration(minutes: 15));
    c.setDwell(c.userStops.last.id, const Duration(minutes: 45));
    await c.plan();
    final notices = (c.state as Done).notices;
    expect(notices, contains(matches(RegExp(r'Tea.*Maghrib'))));
  });

  test('already_prayed_partner_only_when_combine', () {
    var combine = false;
    final c = TripController(
      planner: () => throw StateError('unused'),
      routes: FakeRoutes(),
      places: FakePlaces(),
      searchText: FakePlaces().search,
      settings: () => defaultSettings(
        countryIso2: 'PK',
        madhab: combine ? Madhab2.shafii : Madhab2.hanafi,
      ),
      now: () => DateTime.utc(2026, 6, 1, 8), // ~13:00 PKT
    )..origin = const NamedPlace('Karachi', LatLng(24.86, 67.01));
    expect(c.currentPrayer, Prayer.dhuhr);
    expect(c.combinablePartner, isNull);
    combine = true;
    expect(c.combinablePartner, Prayer.asr);
  });

  test('swap_mosque_adds_user_stop_and_replans', () async {
    final (c, _, built) = fixed();
    await c.plan();
    final planned = (c.state as Done).plan.stops.first;
    expect(planned.alternatives, isNotEmpty);
    final before = built[0];
    await c.swapMosque(planned, planned.alternatives.first);
    expect(c.userStops.last.type, StopType.mosque);
    expect(c.userStops.last.dwell, const Duration(minutes: 20));
    expect(built[0], before + 1);
    expect(c.state, isA<Done>());
  });
}
