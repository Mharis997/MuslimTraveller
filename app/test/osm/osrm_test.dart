import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muslim_traveller/osm/osm_http.dart';
import 'package:muslim_traveller/osm/osrm.dart';
import 'package:muslim_traveller/osm/polyline.dart';
import 'package:planner/planner.dart';

final _t = DateTime.utc(2026);
const _a = LatLng(24.86, 67.01),
    _v = LatLng(25.0, 67.5),
    _b = LatLng(25.39, 68.36);

Map<String, Object?> _step(List<LatLng> p) => {'geometry': encodePolyline(p)};

void main() {
  test('osrm_request_shape', () async {
    late Uri url;
    final c = MockClient((r) async {
      url = r.url;
      return http.Response(
        jsonEncode({
          'code': 'Ok',
          'routes': [
            {
              'legs': [
                {
                  'duration': 1,
                  'distance': 1,
                  'steps': [
                    _step([_a, _v]),
                  ],
                },
                {
                  'duration': 1,
                  'distance': 1,
                  'steps': [
                    _step([_v, _b]),
                  ],
                },
              ],
            },
          ],
        }),
        200,
      );
    });
    await OsrmRouteProvider(OsmHttp(client: c)).route(_a, _b, [_v], _t);
    expect(
      url.toString(),
      'https://router.project-osrm.org/route/v1/driving/'
      '67.01,24.86;67.5,25.0;68.36,25.39'
      '?overview=false&steps=true&geometries=polyline',
    );
  });

  test('osrm_parses_legs_scaled', () async {
    const p1 = LatLng(24.86, 67.01),
        p2 = LatLng(24.9, 67.1),
        p3 = LatLng(25.0, 67.5);
    const p4 = LatLng(25.2, 67.9), p5 = LatLng(25.39, 68.36);
    final c = MockClient(
      (r) async => http.Response(
        jsonEncode({
          'code': 'Ok',
          'routes': [
            {
              'legs': [
                {
                  'duration': 3600,
                  'distance': 1000.4,
                  'steps': [
                    _step([p1, p2]),
                    _step([p2, p3]),
                  ],
                },
                {
                  'duration': 1800,
                  'distance': 500,
                  'steps': [
                    _step([p3, p4]),
                    _step([p4, p5]),
                  ],
                },
              ],
            },
          ],
        }),
        200,
      ),
    );
    final r = await OsrmRouteProvider(OsmHttp(client: c))
        .route(_a, _b, [_v], _t);
    expect(r.legs.length, 2);
    expect(r.legs[0].duration, const Duration(seconds: 4140));
    expect(r.legs[1].duration, const Duration(seconds: 2070));
    expect(r.legs[0].distanceMeters, 1000);
    expect(r.legs[1].distanceMeters, 500);
    expect(r.legs[0].points.length, 3);
    expect(r.legs[0].points[2].lat, closeTo(25.0, 1e-9));
    expect(r.legs[1].points.length, 3);
  });

  test('osrm_not_ok_throws', () async {
    var calls = 0;
    final c = MockClient((r) async {
      calls++;
      return http.Response(
        jsonEncode({
          'code': 'NoRoute',
          'message': 'Impossible route between points',
        }),
        400,
      );
    });
    await expectLater(
      OsrmRouteProvider(OsmHttp(client: c)).route(_a, _b, [], _t),
      throwsA(
        isA<MapServiceException>().having(
          (e) => e.message,
          'message',
          'No driving route found',
        ),
      ),
    );
    expect(calls, 1);
  });

  test('osrm_400_non_json_falls_back', () async {
    var calls = 0;
    final c = MockClient((r) async {
      calls++;
      return calls == 1
          ? http.Response('<html>', 400)
          : http.Response(
              jsonEncode({
                'code': 'Ok',
                'routes': [
                  {
                    'legs': [
                      {
                        'duration': 1,
                        'distance': 1,
                        'steps': [
                          _step([_a, _b]),
                        ],
                      },
                    ],
                  },
                ],
              }),
              200,
            );
    });
    final r = await OsrmRouteProvider(OsmHttp(client: c)).route(_a, _b, [], _t);
    expect(r.legs.length, 1);
    expect(calls, 2);
  });

  test('osrm_falls_back_then_fails', () {
    fakeAsync((fa) {
      final c = MockClient((r) => Completer<http.Response>().future);
      Object? err;
      OsrmRouteProvider(OsmHttp(client: c))
          .route(_a, _b, [], _t)
          .catchError((Object e) {
            err = e;
            return const RouteResult([]);
          });
      fa.elapse(const Duration(seconds: 41));
      expect(err, isA<MapServiceException>());
    });
  });

  test('osrm_spends_budget', () {
    final c = MockClient((r) async => http.Response('', 500));
    expect(
      OsrmRouteProvider(
        OsmHttp(client: c),
        budget: RequestBudget(1),
      ).route(_a, _b, [], _t),
      throwsA(
        isA<MapServiceException>().having(
          (e) => e.message,
          'message',
          'Planning limit reached',
        ),
      ),
    );
  });
}
