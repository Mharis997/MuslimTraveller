import 'package:planner/planner.dart';

import 'endpoints.dart';
import 'osm_http.dart';

/// Place search and reverse country lookup: Photon first, Nominatim as fallback.
class PhotonSearch {
  PhotonSearch(this._http);
  final OsmHttp _http;

  /// [typing]: an as-you-type search, which Nominatim's usage policy
  /// forbids, so it never falls back there.
  Future<List<PlaceCandidate>> search(
    String text, {
    LatLng? near,
    bool typing = false,
  }) async {
    final q = Uri.encodeQueryComponent(text);
    try {
      final b = await _http.getJson(
        'Photon',
        [photonBase],
        '/api/?q=$q&limit=8${near == null ? '' : '&lat=${near.lat}&lon=${near.lng}'}',
        valid: (b) => b is Map && b['features'] is List,
      );
      return [
        for (final f in (b as Map)['features'] as List)
          () {
            final p = f['properties'] as Map? ?? const {};
            final c = f['geometry']['coordinates'] as List;
            final area = p['city'] ?? p['state'];
            return _candidate(
              [p['name'], area].whereType<String>().join(', '),
              (c[1] as num).toDouble(),
              (c[0] as num).toDouble(),
            );
          }(),
      ];
    } on MapServiceException catch (e) {
      if (typing) throw MapServiceException('Search unavailable: ${e.message}');
      try {
        final b = await _http.getJson(
          'Nominatim',
          [nominatimBase],
          '/search?q=$q&format=jsonv2&limit=8',
          valid: (b) => b is List,
        );
        return [
          for (final r in b as List)
            _candidate(
              r['display_name'] as String,
              double.parse(r['lat'] as String),
              double.parse(r['lon'] as String),
            ),
        ];
      } on MapServiceException catch (e) {
        throw MapServiceException('Search unavailable: ${e.message}');
      }
    }
  }

  /// ISO 3166-1 alpha-2, uppercase. Throws [MapServiceException] when unknown.
  Future<String> countryAt(LatLng at) async {
    String? code;
    try {
      final b = await _http.getJson(
        'Photon',
        [photonBase],
        '/reverse?lat=${at.lat}&lon=${at.lng}',
        valid: (b) => b is Map && b['features'] is List,
      );
      final f = (b as Map)['features'] as List;
      code = f.isEmpty
          ? null
          : f.first['properties']?['countrycode'] as String?;
    } on MapServiceException {
      // fall through to Nominatim
    }
    if (code == null) {
      try {
        final b = await _http.getJson(
          'Nominatim',
          [nominatimBase],
          '/reverse?format=jsonv2&lat=${at.lat}&lon=${at.lng}',
          valid: (b) => b is Map,
        );
        code = (b as Map)['address']?['country_code'] as String?;
      } on MapServiceException catch (e) {
        throw MapServiceException('Search unavailable: ${e.message}');
      }
    }
    if (code == null || code.isEmpty) {
      throw const MapServiceException('Search unavailable: country unknown');
    }
    return code.toUpperCase();
  }

  static PlaceCandidate _candidate(String name, double lat, double lon) =>
      PlaceCandidate(
        placeId: '$lat,$lon',
        name: name,
        location: LatLng(lat, lon),
      );
}
