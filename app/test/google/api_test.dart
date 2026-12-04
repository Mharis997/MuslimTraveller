import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muslim_traveller/google/google_api.dart';

final _url = Uri.parse('https://example.googleapis.com/x');

void main() {
  test('api_sends_required_headers', () async {
    late http.Request req;
    final api = GoogleApi(
      client: MockClient((r) async {
        req = r;
        return http.Response('{}', 200);
      }),
      key: 'K',
      certSha1: 'ab:cd:12',
    );
    await api.post(_url, {'a': 1}, fieldMask: 'm.x');
    expect(req.headers['X-Goog-Api-Key'], 'K');
    expect(req.headers['X-Goog-FieldMask'], 'm.x');
    expect(req.headers['X-Android-Package'], 'com.muslimtraveller.app');
    expect(req.headers['X-Android-Cert'], 'ABCD12');
    expect(jsonDecode(req.body), {'a': 1});
  });

  test('api_non_200_throws_google_message', () async {
    final api = GoogleApi(
      client: MockClient(
        (r) async =>
            http.Response('{"error":{"message":"API key not valid"}}', 403),
      ),
      key: 'K',
      certSha1: 'AA',
    );
    await expectLater(
      api.post(_url, {}, fieldMask: 'm'),
      throwsA(
        isA<GoogleApiException>()
            .having((e) => e.status, 'status', 403)
            .having((e) => e.message, 'message', 'API key not valid'),
      ),
    );
  });

  test('api_non_json_error_body_still_throws', () async {
    final api = GoogleApi(
      client: MockClient((r) async => http.Response('<html>', 502)),
      key: 'K',
      certSha1: 'AA',
    );
    await expectLater(
      api.post(_url, {}, fieldMask: 'm'),
      throwsA(isA<GoogleApiException>().having((e) => e.status, 's', 502)),
    );
  });

  test('api_times_out_after_15s', () {
    fakeAsync((async) {
      final api = GoogleApi(
        client: MockClient((r) => Completer<http.Response>().future),
        key: 'K',
        certSha1: 'AA',
      );
      Object? err;
      api.post(_url, {}, fieldMask: 'm').catchError((Object e) {
        err = e;
        return <String, dynamic>{};
      });
      async.elapse(const Duration(seconds: 14));
      expect(err, isNull);
      async.elapse(const Duration(seconds: 2));
      expect(err, isA<TimeoutException>());
    });
  });
}
