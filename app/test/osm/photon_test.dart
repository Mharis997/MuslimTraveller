import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muslim_traveller/osm/osm_http.dart';
import 'package:muslim_traveller/osm/photon.dart';
import 'package:planner/planner.dart';

http.Response _ok(Object body) => http.Response(jsonEncode(body), 200);

PhotonSearch _s(Future<http.Response> Function(http.Request) h) =>
    PhotonSearch(OsmHttp(client: MockClient(h)));

void main() {
  test('photon_search_parses', () async {
    late Uri url;
    final s = _s((r) async {
      url = r.url;
      return _ok({
        'features': [
          {
            'geometry': {
              'coordinates': [74.3, 31.5],
            },
            'properties': {'name': 'Lahore', 'state': 'Punjab'},
          },
        ],
      });
    });
    final r = await s.search('Lahore', near: const LatLng(24.86, 67.01));
    expect(r.single.name, 'Lahore, Punjab');
    expect(r.single.location.lat, 31.5);
    expect(r.single.location.lng, 74.3);
    expect(r.single.detour, Duration.zero);
    expect(url.host, 'photon.komoot.io');
    expect(url.queryParameters['limit'], '8');
    expect(url.queryParameters['lat'], '24.86');
    expect(url.queryParameters['lon'], '67.01');
  });

  test('photon_country', () async {
    late Uri url;
    final s = _s((r) async {
      url = r.url;
      return _ok({
        'features': [
          {
            'properties': {'countrycode': 'PK'},
          },
        ],
      });
    });
    expect(await s.countryAt(const LatLng(24.86, 67.01)), 'PK');
    expect(url.path, '/reverse');
    expect(url.queryParameters['lat'], '24.86');
    expect(url.queryParameters['lon'], '67.01');
  });

  test('photon_country_missing_throws', () async {
    final s = _s((_) async => _ok({'features': []}));
    await expectLater(
      s.countryAt(const LatLng(0, 0)),
      throwsA(isA<MapServiceException>()),
    );
  });

  test('search_falls_back_to_nominatim', () async {
    final urls = <Uri>[];
    final s = _s((r) async {
      urls.add(r.url);
      if (r.url.host == 'photon.komoot.io') return http.Response('', 503);
      if (r.url.path == '/search') {
        return _ok([
          {
            'lat': '31.5',
            'lon': '74.3',
            'display_name': 'Lahore, Punjab, Pakistan',
          },
        ]);
      }
      return _ok({
        'address': {'country_code': 'pk'},
      });
    });
    final r = await s.search('Lahore');
    expect(r.single.name, 'Lahore, Punjab, Pakistan');
    expect(r.single.location.lat, 31.5);
    expect(r.single.location.lng, 74.3);
    expect(
      urls.last.toString(),
      'https://nominatim.openstreetmap.org/search?q=Lahore&format=jsonv2&limit=8',
    );
    expect(await s.countryAt(const LatLng(31.5, 74.3)), 'PK');
    expect(urls.last.path, '/reverse');
    expect(urls.last.queryParameters['format'], 'jsonv2');
  });

  test('typing_never_uses_nominatim', () async {
    final hosts = <String>[];
    final s = _s((r) async {
      hosts.add(r.url.host);
      return http.Response('', 503);
    });
    await expectLater(
      s.search('Lah', typing: true),
      throwsA(
        isA<MapServiceException>().having(
          (e) => e.message,
          'message',
          startsWith('Search unavailable'),
        ),
      ),
    );
    expect(hosts, ['photon.komoot.io']);
  });

  test('search_both_fail_throws', () async {
    final s = _s((_) async => http.Response('', 503));
    await expectLater(
      s.search('x'),
      throwsA(
        isA<MapServiceException>().having(
          (e) => e.message,
          'message',
          startsWith('Search unavailable'),
        ),
      ),
    );
  });
}
