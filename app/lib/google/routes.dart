import 'package:planner/planner.dart';

import 'google_api.dart';
import 'polyline.dart';

class GoogleRouteProvider implements RouteProvider {
  final GoogleApi api;
  GoogleRouteProvider(this.api);

  static final _url = Uri.parse(
    'https://routes.googleapis.com/directions/v2:computeRoutes',
  );

  static Map<String, dynamic> _wp(LatLng p) => {
    'location': {
      'latLng': {'latitude': p.lat, 'longitude': p.lng},
    },
  };

  @override
  Future<RouteResult> route(
    LatLng origin,
    LatLng destination,
    List<LatLng> via,
    DateTime departureUtc,
  ) async {
    final dep = departureUtc.toUtc();
    final json = await api.post(
      _url,
      {
        'origin': _wp(origin),
        'destination': _wp(destination),
        if (via.isNotEmpty) 'intermediates': via.map(_wp).toList(),
        'travelMode': 'DRIVE',
        'routingPreference': 'TRAFFIC_AWARE',
        // Google rejects past departure times.
        if (dep.isAfter(DateTime.now().toUtc()))
          'departureTime': dep.toIso8601String(),
      },
      fieldMask: 'routes.legs.duration,routes.legs.distanceMeters,routes.legs.polyline.encodedPolyline',
    );
    final routes = json['routes'] as List? ?? const [];
    if (routes.isEmpty) throw GoogleApiException(200, 'No driving route found');
    final legs = (routes.first['legs'] as List? ?? const []).map((l) {
      final secs = int.parse((l['duration'] as String).replaceAll('s', ''));
      return Leg(
        decodePolyline(l['polyline']['encodedPolyline'] as String),
        Duration(seconds: secs),
        (l['distanceMeters'] as num? ?? 0).toInt(),
      );
    }).toList();
    return RouteResult(legs);
  }
}
