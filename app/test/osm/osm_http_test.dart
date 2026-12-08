import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muslim_traveller/osm/osm_http.dart';

void main() {
  test('budget_throws_after_limit', () {
    final b = RequestBudget(2)
      ..spend()
      ..spend();
    expect(
      b.spend,
      throwsA(
        isA<MapServiceException>().having(
          (e) => e.message,
          'message',
          'Planning limit reached',
        ),
      ),
    );
  });

  test('get_json_falls_back_on_error', () async {
    var calls = 0;
    final c = MockClient((r) async {
      calls++;
      return r.url.host == 'a.test'
          ? http.Response('', 503)
          : http.Response('{"ok":1}', 200);
    });
    final r = await OsmHttp(client: c)
        .getJson('OSRM', ['https://a.test', 'https://b.test'], '/x');
    expect(r, {'ok': 1});
    expect(calls, 2);
  });

  test('get_json_all_fail_throws', () {
    final c = MockClient((r) async => http.Response('', 429));
    expect(
      OsmHttp(client: c)
          .getJson('OSRM', ['https://a.test', 'https://b.test'], '/x'),
      throwsA(
        isA<MapServiceException>().having(
          (e) => e.message,
          'message',
          startsWith('OSRM unavailable'),
        ),
      ),
    );
  });

  test('all_fail_names_each_server_once', () {
    final c = MockClient(
      (r) async => r.url.host == 'a.test'
          ? http.Response('', 400)
          : http.Response('<html>', 200),
    );
    expect(
      OsmHttp(client: c)
          .postForm('Overpass', ['https://a.test/api', 'https://b.test/api'], {'data': 'q'}),
      throwsA(
        isA<MapServiceException>().having(
          (e) => e.message,
          'message',
          'Overpass unavailable: a.test HTTP 400, b.test bad response',
        ),
      ),
    );
  });

  test('get_json_bad_json_falls_back', () async {
    final c = MockClient(
      (r) async => r.url.host == 'a.test'
          ? http.Response('<html>', 200)
          : http.Response('[1]', 200),
    );
    expect(
      await OsmHttp(client: c)
          .getJson('OSRM', ['https://a.test', 'https://b.test'], '/x'),
      [1],
    );
  });

  test('post_form_sends_form_and_spends_budget', () async {
    late http.Request got;
    final c = MockClient((r) async {
      got = r;
      return http.Response('{"a":2}', 200);
    });
    final b = RequestBudget();
    final r = await OsmHttp(client: c)
        .postForm('Overpass', ['https://a.test/api'], {'data': 'q'}, budget: b);
    expect(r, {'a': 2});
    expect(got.method, 'POST');
    expect(got.bodyFields, {'data': 'q'});
    expect(b.used, 1);
  });
}
