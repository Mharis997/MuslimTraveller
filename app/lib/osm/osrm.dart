import 'package:planner/planner.dart';

import 'endpoints.dart';
import 'osm_http.dart';
import 'polyline.dart';

/// OSRM driving routes. Durations are scaled x1.15 here, and only here.
class OsrmRouteProvider implements RouteProvider {
  OsrmRouteProvider(this._http, {this.budget});
  final OsmHttp _http;
  final RequestBudget? budget;

  @override
  Future<RouteResult> route(
    LatLng origin,
    LatLng destination,
    List<LatLng> via,
    DateTime departureUtc,
  ) async {
    final coords = [
      origin,
      ...via,
      destination,
    ].map((p) => '${p.lng},${p.lat}').join(';');
    final json = await _http.getJson(
      'OSRM',
      osrmBases,
      '/route/v1/driving/$coords?overview=false&steps=true&geometries=polyline',
      budget: budget,
      accept: const {200, 400}, // OSRM answers NoRoute/InvalidValue with 400
    );
    if (json is! Map ||
        json['code'] != 'Ok' ||
        (json['routes'] as List?)?.isNotEmpty != true) {
      throw const MapServiceException('No driving route found');
    }
    final legs = <Leg>[];
    for (final l in ((json['routes'] as List).first as Map)['legs'] as List) {
      final pts = <LatLng>[];
      for (final s in l['steps'] as List) {
        for (final p in decodePolyline(s['geometry'] as String)) {
          if (pts.isEmpty || pts.last.lat != p.lat || pts.last.lng != p.lng) {
            pts.add(p);
          }
        }
      }
      legs.add(
        Leg(
          pts,
          Duration(
            milliseconds: ((l['duration'] as num) * 1.15 * 1000).round(),
          ),
          (l['distance'] as num).round(),
        ),
      );
    }
    return RouteResult(legs);
  }
}
