import 'dart:math';

import 'package:planner/planner.dart';

/// Straight lines between points at 60 km/h, 10 points per leg.
class StraightRouteProvider implements RouteProvider {
  int calls = 0;

  @override
  Future<RouteResult> route(LatLng origin, LatLng destination, List<LatLng> via,
      DateTime departureUtc) async {
    calls++;
    final pts = [origin, ...via, destination];
    final legs = <Leg>[];
    var cum = 0.0;
    for (var i = 0; i + 1 < pts.length; i++) {
      final a = pts[i], b = pts[i + 1];
      final d = distanceMeters(a, b);
      // 60 km/h = 0.06 s/m. Rounding the cumulative time keeps a route through
      // on-line via points exactly as long as the direct one.
      final s0 = (cum * 0.06).round();
      cum += d;
      final s1 = (cum * 0.06).round();
      legs.add(Leg([
        for (var k = 0; k < 10; k++)
          LatLng(
              a.lat + (b.lat - a.lat) * k / 9, a.lng + (b.lng - a.lng) * k / 9)
      ], Duration(seconds: s1 - s0), d.round()));
    }
    return RouteResult(legs);
  }
}

/// Mosques and gas stations within 2 km of the search point. Queries listed in
/// [everywhere] also get a place exactly at the search point, 2 min detour.
class FakePlaceSearch implements PlaceSearch {
  final List<PlaceCandidate> mosques, gasStations;
  final Set<String> everywhere;
  bool throwOn;
  FakePlaceSearch({
    this.mosques = const [],
    this.gasStations = const [],
    this.everywhere = const {},
    this.throwOn = false,
  });

  List<PlaceCandidate> _find(String query, LatLng p, num radius) {
    if (throwOn) throw StateError('place search failed');
    return [
      if (everywhere.contains(query))
        PlaceCandidate(
            placeId: '$query@${p.lat},${p.lng}',
            name: '$query at ${p.lng.toStringAsFixed(3)}',
            location: p,
            detour: const Duration(minutes: 2)),
      for (final c in query == 'mosque' ? mosques : gasStations)
        if (distanceMeters(c.location, p) <= radius) c,
    ];
  }

  @override
  Future<List<PlaceCandidate>> alongRoute(
          String query, List<LatLng> polyline, LatLng near) async =>
      _find(query, near, 2000);

  @override
  Future<List<PlaceCandidate>> near(
          String query, LatLng at, int radiusMeters) async =>
      _find(query, at, min(radiusMeters, 2000));
}
