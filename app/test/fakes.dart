import 'dart:async';

import 'package:muslim_traveller/trip/trip_controller.dart';
import 'package:planner/planner.dart';

/// Straight lines at 60 km/h, one leg per hop.
class FakeRoutes implements RouteProvider {
  int calls = 0;
  Object? error;

  /// When set, every route waits for it.
  Completer<void>? gate;

  @override
  Future<RouteResult> route(
    LatLng origin,
    LatLng destination,
    List<LatLng> via,
    DateTime departureUtc,
  ) async {
    calls++;
    await gate?.future;
    if (error != null) throw error!;
    final pts = [origin, ...via, destination];
    return RouteResult([
      for (var i = 0; i + 1 < pts.length; i++)
        Leg(
          [pts[i], pts[i + 1]],
          Duration(
            seconds: (distanceMeters(pts[i], pts[i + 1]) * 0.06).round(),
          ),
          distanceMeters(pts[i], pts[i + 1]).round(),
        ),
    ]);
  }
}

class FakePlaces implements PlaceSearch {
  Map<String, List<PlaceCandidate>> along = {};
  List<PlaceCandidate> nearby = [];
  List<PlaceCandidate> text = [];
  Object? error;
  final searches = <String>[];

  /// Whether each search came from typing (true) or a submit (false).
  final typing = <bool>[];

  @override
  Future<List<PlaceCandidate>> alongRoute(
    String query,
    List<LatLng> polyline,
    LatLng near,
  ) async {
    if (error != null) throw error!;
    return along[query] ?? [];
  }

  @override
  Future<List<PlaceCandidate>> near(
    String query,
    LatLng at,
    int radiusMeters,
  ) async {
    if (error != null) throw error!;
    return nearby;
  }

  Future<List<PlaceCandidate>> search(
    String q, {
    LatLng? near,
    bool typing = false,
  }) async {
    searches.add(q);
    this.typing.add(typing);
    if (error != null) throw error!;
    return text;
  }
}

/// A controller on fakes, using the adhan planner at a fixed clock.
TripController fakeController({
  FakeRoutes? routes,
  FakePlaces? places,
  PlannerSettings? settings,
  DateTime? now,
}) {
  final r = routes ?? FakeRoutes(), p = places ?? FakePlaces();
  final s =
      settings ?? defaultSettings(countryIso2: 'PK', madhab: Madhab2.hanafi);
  final clock = now ?? DateTime.utc(2026, 6, 1, 1);
  return TripController(
    planner: () => TripPlanner.adhan(r, p, s, now: () => clock),
    routes: r,
    places: p,
    searchText: p.search,
    settings: () => s,
    now: () => clock,
  );
}
