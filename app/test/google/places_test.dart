import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muslim_traveller/google/google_api.dart';
import 'package:muslim_traveller/google/places.dart';
import 'package:muslim_traveller/google/polyline.dart';
import 'package:planner/planner.dart';

const _mask = 'places.id,places.displayName,places.location,places.rating';
const _near = LatLng(10, 20);

({GooglePlaceSearch s, List<http.Request> reqs}) _make(String body) {
  final reqs = <http.Request>[];
  final api = GoogleApi(
    client: MockClient((r) async {
      reqs.add(r);
      return http.Response(body, 200);
    }),
    key: 'K',
    certSha1: 'AA',
  );
  return (s: GooglePlaceSearch(api), reqs: reqs);
}

Map<String, dynamic> _body(http.Request r) =>
    jsonDecode(r.body) as Map<String, dynamic>;

void main() {
  test('along_route_request_shape', () async {
    final m = _make('{}');
    final line = [const LatLng(10, 20), const LatLng(11, 21)];
    await m.s.alongRoute('mosque', line, _near);
    final r = m.reqs.single;
    expect(
      r.url.toString(),
      'https://places.googleapis.com/v1/places:searchText',
    );
    expect(r.headers['X-Goog-FieldMask'], _mask);
    final b = _body(r);
    expect(b['textQuery'], 'mosque');
    expect(
      b['searchAlongRouteParameters']['polyline']['encodedPolyline'],
      encodePolyline(line),
    );
    expect(b['locationBias']['circle']['center'], {
      'latitude': 10.0,
      'longitude': 20.0,
    });
    expect(b['locationBias']['circle']['radius'], 10000);
  });

  test('along_route_parses_candidates', () async {
    final m = _make(
      jsonEncode({
        'places': [
          {
            'id': 'p1',
            'displayName': {'text': 'Masjid X'},
            'location': {'latitude': 10.0, 'longitude': 20.1},
            'rating': 4.5,
          },
          {
            'id': 'p2',
            'displayName': {'text': 'Masjid Y'},
            'location': {'latitude': 10.0, 'longitude': 20.0},
          },
        ],
      }),
    );
    // route passes through (10,20): p1 is ~11 km away -> 2*11/30h ~ 44 min
    final res = await m.s.alongRoute('mosque', [const LatLng(10, 20)], _near);
    expect(res[0].placeId, 'p1');
    expect(res[0].name, 'Masjid X');
    expect(res[0].location.lng, 20.1);
    expect(res[0].rating, 4.5);
    expect(res[0].detour.inMinutes, inInclusiveRange(40, 50));
    expect(res[0].detour.inSeconds % 60, 0);
    expect(res[1].rating, isNull);
    expect(res[1].detour, const Duration(minutes: 2)); // minimum
  });

  test('near_maps_query_to_type', () async {
    final m = _make('{}');
    await m.s.near('mosque', _near, 500);
    await m.s.near('gas station', _near, 500);
    final r = m.reqs.first;
    expect(
      r.url.toString(),
      'https://places.googleapis.com/v1/places:searchNearby',
    );
    expect(r.headers['X-Goog-FieldMask'], _mask);
    final b = _body(r);
    expect(b['includedTypes'], ['mosque']);
    expect(b['maxResultCount'], 10);
    expect(b['locationRestriction']['circle'], {
      'center': {'latitude': 10.0, 'longitude': 20.0},
      'radius': 500,
    });
    expect(_body(m.reqs[1])['includedTypes'], ['gas_station']);
  });

  test('empty_places_response_is_empty_list', () async {
    final m = _make('{}');
    expect(await m.s.alongRoute('mosque', [_near], _near), isEmpty);
    expect(await m.s.near('mosque', _near, 5), isEmpty);
    expect(await m.s.search('x'), isEmpty);
  });

  test('search_uses_text_search_with_optional_bias', () async {
    final m = _make('{}');
    await m.s.search('Heathrow');
    await m.s.search('Heathrow', near: _near);
    expect(_body(m.reqs[0]).containsKey('locationBias'), isFalse);
    expect(_body(m.reqs[0])['textQuery'], 'Heathrow');
    expect(_body(m.reqs[1])['locationBias']['circle']['radius'], 50000);
  });
}
