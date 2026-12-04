import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muslim_traveller/google/google_api.dart';
import 'package:muslim_traveller/google/polyline.dart';
import 'package:muslim_traveller/google/routes.dart';
import 'package:planner/planner.dart';

const _a = LatLng(1, 2), _b = LatLng(3, 4), _v = LatLng(2, 3);

({GoogleRouteProvider p, List<http.Request> reqs}) _make(String body) {
  final reqs = <http.Request>[];
  final api = GoogleApi(
    client: MockClient((r) async {
      reqs.add(r);
      return http.Response(body, 200);
    }),
    key: 'K',
    certSha1: 'AA',
  );
  return (p: GoogleRouteProvider(api), reqs: reqs);
}

void main() {
  test('route_request_shape', () async {
    final m = _make(
      '{"routes":[{"legs":[{"duration":"60s","distanceMeters":1,'
      '"polyline":{"encodedPolyline":"${encodePolyline([_a, _v])}"}}]}]}',
    );
    final dep = DateTime.now().toUtc().add(const Duration(hours: 2));
    await m.p.route(_a, _b, [_v], dep).catchError((_) => const RouteResult([]));
    final r = m.reqs.single;
    expect(
      r.url.toString(),
      'https://routes.googleapis.com/directions/v2:computeRoutes',
    );
    expect(
      r.headers['X-Goog-FieldMask'],
      'routes.legs.duration,routes.legs.distanceMeters,routes.legs.polyline.encodedPolyline',
    );
    final b = jsonDecode(r.body) as Map<String, dynamic>;
    expect(b['origin'], {
      'location': {
        'latLng': {'latitude': 1.0, 'longitude': 2.0},
      },
    });
    expect(b['destination']['location']['latLng'], {
      'latitude': 3.0,
      'longitude': 4.0,
    });
    expect(b['intermediates'][0]['location']['latLng'], {
      'latitude': 2.0,
      'longitude': 3.0,
    });
    expect(b['travelMode'], 'DRIVE');
    expect(b['routingPreference'], 'TRAFFIC_AWARE');
    expect(b['departureTime'], dep.toIso8601String());
    expect(b['departureTime'], endsWith('Z'));
  });

  test('route_without_routes_throws', () async {
    for (final body in ['{}', '{"routes":[]}']) {
      await expectLater(
        _make(body).p.route(_a, _b, [], DateTime.now().toUtc()),
        throwsA(
          isA<GoogleApiException>().having((e) => e.message, 'message', 'No driving route found'),
        ),
      );
    }
  });

  test('route_parses_legs', () async {
    final p1 = [_a, _v], p2 = [_v, _b];
    final m = _make(
      jsonEncode({
        'routes': [
          {
            'legs': [
              {
                'duration': '3600s',
                'distanceMeters': 1000,
                'polyline': {'encodedPolyline': encodePolyline(p1)},
              },
              {
                'duration': '7200s',
                'distanceMeters': 2000,
                'polyline': {'encodedPolyline': encodePolyline(p2)},
              },
            ],
          },
        ],
      }),
    );
    final res = await m.p.route(_a, _b, [
      _v,
    ], DateTime.now().toUtc().add(const Duration(hours: 1)));
    expect(res.legs.length, 2);
    expect(res.legs[0].duration, const Duration(hours: 1));
    expect(res.legs[1].duration, const Duration(hours: 2));
    expect(res.legs[1].distanceMeters, 2000);
    expect(res.legs[0].points.length, 2);
    expect(res.legs[0].points[1].lat, closeTo(2, 1e-5));
  });

  test('route_departure_in_past_is_omitted', () async {
    final m = _make('{"routes":[{"legs":[]}]}');
    await m.p.route(
      _a,
      _b,
      [],
      DateTime.now().toUtc().subtract(const Duration(hours: 1)),
    );
    final b = jsonDecode(m.reqs.single.body) as Map<String, dynamic>;
    expect(b.containsKey('departureTime'), isFalse);
    expect(b.containsKey('intermediates'), isFalse);
  });
}
