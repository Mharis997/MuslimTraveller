import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_traveller/osm/osm_http.dart';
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
(TripController, FakePlaces, List<int>) fixed([FakeRoutes? routes]) {
  final r = routes ?? FakeRoutes(), p = FakePlaces();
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

  test('map_service_error_is_failed_never_noRisk', () async {
    final (c, p, _) = fixed();
    p.error = MapServiceException('Overpass unavailable: 429');
    await c.plan();
    expect(c.state, isA<Failed>());
    expect((c.state as Failed).message, 'Overpass unavailable: 429');
    expect(c.state is! NoRisk, true);
  });

  test('plan_uses_now_as_departure', () async {
    DateTime? got;
    final p = FakePlaces(), r = _Spy(FakeRoutes(), (d) => got = d);
    final c =
        TripController(
            planner: () => TripPlanner(r, p, windows, hanafi, now: () => t0),
            routes: r,
            places: p,
            searchText: p.search,
            settings: () => hanafi,
            now: () => t0,
          )
          ..origin = a
          ..destination = b;
    await c.plan();
    expect(got, t0);
  });

  test('no_mosque_plan_shows_prayer_stop_notice', () async {
    final (c, p, _) = fixed();
    p.along['mosque'] = [];
    p.along['gas station'] = [mosque('Gas1', 0.28)];
    await c.plan();
    expect(
      (c.state as Done).notices,
      contains(contains('No mosque on route for')),
    );
  });

  test('first_plan_shows_planner_notices', () async {
    final (c, p, _) = fixed();
    p.along['mosque'] = [];
    p.along['gas station'] = [mosque('Gas1', 0.28)];
    await c.plan();
    expect(
      (c.state as Done).notices,
      contains(predicate<String>((n) => n.startsWith('No mosque on route'))),
    );
  });

  test('edit_after_failure_clears_error', () async {
    final (c, p, _) = fixed();
    p.error = MapServiceException('Overpass unavailable: 429');
    await c.plan();
    expect(c.state, isA<Failed>());
    c.destination = NamedPlace('C', along(0.9));
    expect(c.state, isA<Idle>());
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

  test('edit_during_planning_drops_stale_result', () async {
    final r = FakeRoutes();
    final (c, _, _) = fixed(r);
    await c.plan();
    final first = c.last;
    expect(first, isA<Planned>());
    r.gate = Completer<void>();
    final planning = c.plan();
    expect(c.state, isA<Planning>());
    await c.swapMosque(
      (first! as Planned).stops.first,
      mosque('M2', 0.30),
    ); // ignored while planning
    expect(c.userStops, isEmpty);
    c.addStop(NamedPlace('Tea', along(0.5)), StopType.tea);
    r.gate!.complete();
    await planning;
    expect(c.state, isA<Idle>());
    expect(identical(c.last, first), true);
  });

  test('settings_change_during_planning_drops_stale_result', () async {
    final r = FakeRoutes();
    final (c, _, _) = fixed(r);
    await c.plan();
    final first = c.last;
    expect(first, isA<Planned>());
    r.gate = Completer<void>();
    final planning = c.plan();
    expect(c.state, isA<Planning>());
    c.settingsChanged();
    r.gate!.complete();
    await planning;
    expect(c.state, isA<Idle>());
    expect(identical(c.last, first), true);
  });

  test('already_prayed_expires_with_its_window', () async {
    var clock = t0; // ~13:00 PKT, inside Dhuhr
    final r = FakeRoutes(), p = FakePlaces();
    final c =
        TripController(
            planner: () => TripPlanner.adhan(r, p, hanafi, now: () => clock),
            routes: r,
            places: p,
            searchText: p.search,
            settings: () => hanafi,
            now: () => clock,
          )
          ..origin = a
          ..destination = b;
    expect(c.currentPrayer, Prayer.dhuhr);
    c.setPrayed(Prayer.dhuhr, true);
    CoverageKind dhuhr() => (c.state as Done).plan.coverage
        .firstWhere((x) => x.window.prayer == Prayer.dhuhr)
        .kind;
    await c.plan();
    // Dhuhr ticked and Asr met at the destination: nothing at risk.
    expect(c.state, isA<NoRisk>());

    clock = t0.add(const Duration(hours: 24)); // Dhuhr again, the next day
    expect(c.currentPrayer, Prayer.dhuhr);
    expect(c.alreadyPrayed, isEmpty);
    await c.plan();
    expect(dhuhr(), isNot(CoverageKind.alreadyPrayed));
  });
}

class _Spy implements RouteProvider {
  _Spy(this.inner, this.onDeparture);
  final RouteProvider inner;
  final void Function(DateTime) onDeparture;
  @override
  Future<RouteResult> route(
    LatLng o,
    LatLng d,
    List<LatLng> via,
    DateTime dep,
  ) {
    onDeparture(dep);
    return inner.route(o, d, via, dep);
  }
}
