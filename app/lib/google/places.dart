import 'package:planner/planner.dart';

import 'google_api.dart';
import 'polyline.dart';

const _mask = 'places.id,places.displayName,places.location,places.rating';
const _types = {'mosque': 'mosque', 'gas station': 'gas_station'};

class GooglePlaceSearch implements PlaceSearch {
  final GoogleApi api;
  GooglePlaceSearch(this.api);

  static final _text = Uri.parse(
    'https://places.googleapis.com/v1/places:searchText',
  );
  static final _nearby = Uri.parse(
    'https://places.googleapis.com/v1/places:searchNearby',
  );

  static Map<String, dynamic> _circle(LatLng c, int radius) => {
    'circle': {
      'center': {'latitude': c.lat, 'longitude': c.lng},
      'radius': radius,
    },
  };

  /// Free-text search for the editor; biased to [near] when given.
  Future<List<PlaceCandidate>> search(String text, {LatLng? near}) async =>
      _parse(
        await api.post(_text, {
          'textQuery': text,
          if (near != null) 'locationBias': _circle(near, 50000),
        }, fieldMask: _mask),
      );

  @override
  Future<List<PlaceCandidate>> alongRoute(
    String query,
    List<LatLng> polyline,
    LatLng near,
  ) async {
    final json = await api.post(_text, {
      'textQuery': query,
      'searchAlongRouteParameters': {
        'polyline': {'encodedPolyline': encodePolyline(polyline)},
      },
      'locationBias': _circle(near, 10000),
    }, fieldMask: _mask);
    return _parse(json, polyline);
  }

  @override
  Future<List<PlaceCandidate>> near(
    String query,
    LatLng at,
    int radiusMeters,
  ) async => _parse(
    await api.post(_nearby, {
      'includedTypes': [_types[query] ?? query.replaceAll(' ', '_')],
      'maxResultCount': 10,
      'locationRestriction': _circle(at, radiusMeters),
    }, fieldMask: _mask),
  );

  List<PlaceCandidate> _parse(
    Map<String, dynamic> json, [
    List<LatLng> route = const [],
  ]) {
    return (json['places'] as List? ?? const []).map((p) {
      final loc = LatLng(
        (p['location']['latitude'] as num).toDouble(),
        (p['location']['longitude'] as num).toDouble(),
      );
      return PlaceCandidate(
        placeId: p['id'] as String,
        name: (p['displayName']?['text'] as String?) ?? '',
        location: loc,
        rating: (p['rating'] as num?)?.toDouble(),
        detour: _detour(loc, route),
      );
    }).toList();
  }

  // shortcut: geometric detour estimate, replace with routingSummaries in Plan 3
  static Duration _detour(LatLng p, List<LatLng> route) {
    if (route.isEmpty) return Duration.zero;
    final d = route
        .map((r) => distanceMeters(p, r))
        .reduce((a, b) => a < b ? a : b);
    final minutes = (2 * d / (30000 / 60)).ceil(); // round trip at 30 km/h
    return Duration(minutes: minutes < 2 ? 2 : minutes);
  }
}
