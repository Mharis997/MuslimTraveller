import 'models.dart';

/// One leg of a route: the polyline and driving time between two stops.
class Leg {
  /// The leg's polyline; at least one point.
  final List<LatLng> points;
  final Duration duration;
  final int distanceMeters;
  const Leg(this.points, this.duration, this.distanceMeters);
}

/// A route from [RouteProvider.route]. The planner checks this contract and
/// throws `PlannerException` when it is broken: `legs.length ==
/// via.length + 1`, every leg has at least one point, and no leg has a
/// negative duration.
class RouteResult {
  final List<Leg> legs;
  const RouteResult(this.legs);
}

/// Port for a traffic-aware routing service (e.g. Google Routes).
abstract class RouteProvider {
  /// The route from [origin] through [via], in order, to [destination],
  /// leaving at [departureUtc]: one [Leg] per hop, so `via.length + 1` legs.
  Future<RouteResult> route(LatLng origin, LatLng destination, List<LatLng> via,
      DateTime departureUtc);
}

/// Port for a place search service (e.g. Google Places).
abstract class PlaceSearch {
  /// Places matching [query] ("mosque", "gas station") along [polyline],
  /// biased toward [near], each with its round-trip [PlaceCandidate.detour].
  Future<List<PlaceCandidate>> alongRoute(
      String query, List<LatLng> polyline, LatLng near);

  /// Places matching [query] within [radiusMeters] of [at].
  Future<List<PlaceCandidate>> near(String query, LatLng at, int radiusMeters);
}
