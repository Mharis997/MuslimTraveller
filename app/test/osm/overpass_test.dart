import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muslim_traveller/osm/endpoints.dart';
import 'package:muslim_traveller/osm/osm_http.dart';
import 'package:muslim_traveller/osm/overpass.dart';
import 'package:planner/planner.dart';

const _at = LatLng(24.86, 67.01);

http.Response _ok(Object body) => http.Response(jsonEncode(body), 200);

OverpassPlaceSearch _search(
  Future<http.Response> Function(http.Request) h, {
  RequestBudget? budget,
  Map<String, List<PlaceCandidate>>? cache,
}) => OverpassPlaceSearch(
  OsmHttp(client: MockClient(h)),
  budget: budget,
  cache: cache,
);

void main() {
  test('overpass_query_text', () async {
    final forms = <Map<String, String>>[];
    final s = _search((r) async {
      forms.add(r.bodyFields);
      return _ok({'elements': []});
    });
    await s.near('mosque', _at, 500);
    await s.near('gas station', _at, 500);
    expect(
      forms[0]['data'],
      '[out:json][timeout:25];nwr["amenity"="place_of_worship"]["religion"="muslim"](around:500,24.86,67.01);out center 30;',
    );
    expect(
      forms[1]['data'],
      '[out:json][timeout:25];nwr["amenity"="fuel"](around:500,24.86,67.01);out center 30;',
    );
    expect(() => s.near('cafe', _at, 500), throwsArgumentError);
  });

  test('overpass_parses_nodes_and_ways', () async {
    final s = _search(
      (_) async => _ok({
        'elements': [
          {
            'type': 'node',
            'id': 1,
            'lat': 24.87,
            'lon': 67.02,
            'tags': {'name': 'A'},
          },
          {
            'type': 'way',
            'id': 2,
            'center': {'lat': 24.88, 'lon': 67.03},
            'tags': {'name': 'B'},
          },
        ],
      }),
    );
    final r = await s.near('mosque', _at, 500);
    expect(r.map((c) => c.placeId), ['osm:node/1', 'osm:way/2']);
    expect(r.map((c) => c.name), ['A', 'B']);
    expect(r[1].location.lat, 24.88);
    expect(r[0].rating, isNull);
  });

  test('unnamed_places_get_default_names', () async {
    final s = _search(
      (_) async => _ok({
        'elements': [
          {'type': 'node', 'id': 1, 'lat': 1.0, 'lon': 2.0},
        ],
      }),
    );
    expect((await s.near('mosque', _at, 500)).single.name, 'Mosque');
    expect((await s.near('gas station', _at, 500)).single.name, 'Fuel station');
  });

  test('overpass_empty_is_valid', () async {
    final s = _search((_) async => _ok({'elements': []}));
    expect(await s.near('mosque', _at, 500), isEmpty);
  });

  test('overpass_remark_throws', () async {
    var calls = 0;
    final s = _search((_) async {
      calls++;
      return _ok({'elements': [], 'remark': 'runtime error: Query timed out'});
    });
    await expectLater(
      s.near('mosque', _at, 500),
      throwsA(isA<MapServiceException>()),
    );
    expect(calls, overpassBases.length); // one per server, no widening
  });

  test('overpass_missing_elements_throws', () async {
    final s = _search((_) async => _ok({'foo': 1}));
    await expectLater(
      s.near('mosque', _at, 500),
      throwsA(isA<MapServiceException>()),
    );
  });

  test('overpass_429_uses_fallback', () async {
    var n = 0;
    final s = _search((_) async {
      if (n++ == 0) return http.Response('slow down', 429);
      return _ok({
        'elements': [
          {'type': 'node', 'id': 1, 'lat': 1.0, 'lon': 2.0},
        ],
      });
    });
    expect(await s.near('mosque', _at, 500), hasLength(1));
  });

  test('along_route_widens_radius', () async {
    final data = <String>[];
    final s = _search((r) async {
      data.add(r.bodyFields['data']!);
      return _ok({
        'elements': data.length == 1
            ? []
            : [
                {'type': 'node', 'id': 1, 'lat': 24.87, 'lon': 67.02},
              ],
      });
    });
    final r = await s.alongRoute('mosque', [_at], _at);
    expect(data[0], contains('around:5000,'));
    expect(data[1], contains('around:15000,'));
    expect(r, hasLength(1));
  });

  test('along_route_detour', () async {
    // 1 km north of the only route point: 2 km round trip at 30 km/h = 4 min.
    final p = LatLng(_at.lat + 1000 / 111195, _at.lng);
    final s = _search(
      (_) async => _ok({
        'elements': [
          {'type': 'node', 'id': 1, 'lat': p.lat, 'lon': p.lng},
        ],
      }),
    );
    final r = await s.alongRoute('mosque', [_at], _at);
    expect(r.single.detour, const Duration(minutes: 4));
  });

  test('overpass_cache_hits_are_free', () async {
    var calls = 0;
    final s = _search((_) async {
      calls++;
      return _ok({'elements': []});
    }, budget: RequestBudget(1));
    await s.near('mosque', _at, 500);
    await s.near('mosque', const LatLng(24.8601, 67.0099), 500);
    expect(calls, 1);
  });

  test('overpass_unparseable_elements_throw', () async {
    final s = _search(
      (_) async => _ok({
        'elements': [
          {'x': 1},
        ],
      }),
    );
    await expectLater(
      s.near('mosque', _at, 500),
      throwsA(isA<MapServiceException>()),
    );
  });

  test('along_route_failure_does_not_widen', () async {
    var calls = 0;
    final s = _search((_) async {
      calls++;
      return http.Response('', 503);
    });
    await expectLater(
      s.alongRoute('mosque', [_at], _at),
      throwsA(isA<MapServiceException>()),
    );
    expect(calls, overpassBases.length); // one per server, no widening
  });
}
