import 'package:planner/planner.dart';
import 'package:test/test.dart';

import 'fakes.dart';
import 'planner_test.dart' show h, km, haris, hanafi;

/// An adapter that breaks the port contract by rewriting the route's legs.
class _BadRoutes extends StraightRouteProvider {
  final List<Leg> Function(List<Leg>) bend;
  _BadRoutes(this.bend);
  @override
  Future<RouteResult> route(
          LatLng o, LatLng d, List<LatLng> v, DateTime t) async =>
      RouteResult(bend((await super.route(o, d, v, t)).legs));
}

class _ThrowingRoutes implements RouteProvider {
  @override
  Future<RouteResult> route(LatLng o, LatLng d, List<LatLng> v, DateTime t) =>
      throw StateError('route down');
}

TripPlanner planner(
        {RouteProvider? routes, FakePlaceSearch? places, DateTime? now}) =>
    TripPlanner(
        routes ?? StraightRouteProvider(),
        places ?? FakePlaceSearch(everywhere: {'mosque'}),
        FixedWindowSource(haris),
        hanafi,
        now: () => now ?? h(0));

TripRequest req({LatLng? dest, DateTime? dep, List<Stop> stops = const []}) =>
    TripRequest(
        origin: km(0),
        destination: dest ?? km(440),
        departure: dep ?? h(11),
        userStops: stops);

void main() {
  test('provider_error_throws', () {
    expect(planner(places: FakePlaceSearch(throwOn: true)).plan(req()),
        throwsA(isA<PlannerException>()));
    expect(planner(routes: _ThrowingRoutes()).plan(req()),
        throwsA(isA<PlannerException>()));
  });

  test('origin_equals_destination_throws', () {
    expect(
        planner().plan(req(dest: km(0.01))),
        throwsA(isA<PlannerException>()
            .having((e) => e.message, 'message', 'origin equals destination')));
  });

  test('non_utc_departure_throws', () {
    expect(planner().plan(req(dep: DateTime(2026, 6, 1, 11))),
        throwsA(isA<PlannerException>()));
  });

  test('past_departure_clamped', () async {
    final r = await planner(now: h(11)).plan(req(dep: h(9))) as Planned;
    expect(r.timeline.departure, h(11));
    // p2b: a clock in local time still yields a UTC departure.
    final local = await planner(now: h(11).toLocal()).plan(req(dep: h(9)));
    expect((local as Planned).timeline.departure.isUtc, isTrue);
  });

  test('route_contract_violations_throw', () async {
    final bends = <String, List<Leg> Function(List<Leg>)>{
      // p2: the first leg split in two, so legs == via + 2.
      'extra leg': (ls) => [
            Leg(ls.first.points.sublist(0, 5), ls.first.duration ~/ 2, 0),
            Leg(ls.first.points.sublist(4), ls.first.duration ~/ 2, 0),
            ...ls.skip(1),
          ],
      'no points': (ls) =>
          [for (final l in ls) Leg(const [], l.duration, l.distanceMeters)],
      'negative duration': (ls) => [
            for (final l in ls)
              Leg(l.points, -const Duration(minutes: 1), l.distanceMeters)
          ],
    };
    for (final e in bends.entries) {
      await expectLater(planner(routes: _BadRoutes(e.value)).plan(req()),
          throwsA(isA<PlannerException>()),
          reason: e.key);
    }
  });

  test('negative_dwell_throws', () {
    // p2c
    final neg = Stop(
        id: 't',
        type: StopType.tea,
        name: 'tea',
        location: km(100),
        dwell: const Duration(hours: -2),
        userAdded: true);
    expect(planner().plan(req(stops: [neg])), throwsA(isA<PlannerException>()));
  });

  test('timeline_rejects_mismatched_stops', () {
    final r = RouteResult([
      Leg([km(0), km(1)], const Duration(minutes: 1), 1000)
    ]);
    final s = Stop(
        id: 's',
        type: StopType.tea,
        name: 's',
        location: km(1),
        dwell: Duration.zero);
    expect(() => Timeline(r, [s], h(11)), throwsArgumentError);
    expect(
        () =>
            Timeline(const RouteResult([Leg([], Duration.zero, 0)]), [], h(11)),
        throwsArgumentError);
  });
}
