import 'package:planner/planner.dart';

import 'endpoints.dart';
import 'osm_http.dart';

class OverpassPlaceSearch implements PlaceSearch {
  OverpassPlaceSearch(
    this._http, {
    this.budget,
    Map<String, List<PlaceCandidate>>? cache,
  }) : _cache = cache ?? {};
  final OsmHttp _http;
  final RequestBudget? budget;
  final Map<String, List<PlaceCandidate>> _cache;

  @override
  Future<List<PlaceCandidate>> near(String query, LatLng at, int radiusMeters) {
    _filter(query); // reject unknown queries before the cache
    final key =
        '$query|${at.lat.toStringAsFixed(3)}|${at.lng.toStringAsFixed(3)}|$radiusMeters';
    final hit = _cache[key];
    if (hit != null) return Future.value(hit);
    return _fetch(query, at, radiusMeters).then((r) => _cache[key] = r);
  }

  @override
  Future<List<PlaceCandidate>> alongRoute(
    String query,
    List<LatLng> polyline,
    LatLng near,
  ) async {
    var found = await this.near(query, near, 5000);
    if (found.isEmpty) found = await this.near(query, near, 15000);
    return [
      for (final c in found)
        PlaceCandidate(
          placeId: c.placeId,
          name: c.name,
          location: c.location,
          detour: _detour(c.location, polyline),
        ),
    ];
  }

  static String _filter(String query) => switch (query) {
    'mosque' => 'nwr["amenity"="place_of_worship"]["religion"="muslim"]',
    'gas station' => 'nwr["amenity"="fuel"]',
    _ => throw ArgumentError.value(query, 'query', 'unsupported'),
  };

  Future<List<PlaceCandidate>> _fetch(
    String query,
    LatLng at,
    int radius,
  ) async {
    final q =
        '[out:json][timeout:25];${_filter(query)}(around:$radius,${at.lat},${at.lng});out center 30;';
    final body = await _http.postForm(
      'Overpass',
      overpassBases,
      {'data': q},
      budget: budget,
      // A remark means a timed-out or partial run, never "nothing found".
      valid: (b) => b is Map && b['elements'] is List && b['remark'] == null,
    );
    final fallback = query == 'mosque' ? 'Mosque' : 'Fuel station';
    final elements = (body as Map)['elements'] as List;
    final out = <PlaceCandidate>[];
    for (final e in elements) {
      final c = e['center'] as Map? ?? e as Map;
      final lat = c['lat'], lon = c['lon'];
      if (lat is! num || lon is! num) continue;
      out.add(
        PlaceCandidate(
          placeId: 'osm:${e['type']}/${e['id']}',
          name: (e['tags']?['name'] as String?) ?? fallback,
          location: LatLng(lat.toDouble(), lon.toDouble()),
        ),
      );
    }
    if (elements.isNotEmpty && out.isEmpty) {
      throw const MapServiceException('Overpass unavailable: bad response');
    }
    return out;
  }

  // shortcut: geometric detour from the nearest route vertex, upgrade to OSRM table lookups if detours prove too coarse
  static Duration _detour(LatLng p, List<LatLng> route) {
    if (route.isEmpty) return Duration.zero;
    final d = route
        .map((r) => distanceMeters(p, r))
        .reduce((a, b) => a < b ? a : b);
    final minutes = (2 * d / (30000 / 60)).ceil(); // round trip at 30 km/h
    return Duration(minutes: minutes < 2 ? 2 : minutes);
  }
}
