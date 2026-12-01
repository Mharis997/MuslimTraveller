import 'package:planner/planner.dart';
import 'package:test/test.dart';

import 'fakes.dart';
import 'planner_test.dart' show h, km, haris, hanafi;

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

TripRequest req({LatLng? dest, DateTime? dep}) => TripRequest(
    origin: km(0), destination: dest ?? km(440), departure: dep ?? h(11));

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
  });
}
