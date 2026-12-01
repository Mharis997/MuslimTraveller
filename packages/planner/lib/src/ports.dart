import 'models.dart';

class Leg {
  final List<LatLng> points;
  final Duration duration;
  final int distanceMeters;
  const Leg(this.points, this.duration, this.distanceMeters);
}

/// legs.length == via.length + 1
class RouteResult {
  final List<Leg> legs;
  const RouteResult(this.legs);
}

abstract class RouteProvider {
  Future<RouteResult> route(LatLng origin, LatLng destination, List<LatLng> via,
      DateTime departureUtc);
}

abstract class PlaceSearch {
  Future<List<PlaceCandidate>> alongRoute(
      String query, List<LatLng> polyline, LatLng near);
  Future<List<PlaceCandidate>> near(String query, LatLng at, int radiusMeters);
}
