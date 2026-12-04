import 'dart:convert';

import 'package:http/http.dart' as http;

import '../env.dart';

class GoogleApiException implements Exception {
  final int status;
  final String message;
  GoogleApiException(this.status, this.message);
  @override
  String toString() => 'GoogleApiException($status): $message';
}

/// Authenticated JSON POST to a Google REST API (key + Android app restriction).
class GoogleApi {
  final http.Client _client;
  final String _key;
  final String _cert;

  GoogleApi({
    http.Client? client,
    String key = Env.mapsApiKey,
    String certSha1 = Env.certSha1,
  }) : _client = client ?? http.Client(),
       // ignore: prefer_initializing_formals
       _key = key,
       _cert = certSha1.replaceAll(':', '').toUpperCase();

  Future<Map<String, dynamic>> post(
    Uri url,
    Map<String, dynamic> body, {
    required String fieldMask,
  }) async {
    final res = await _client
        .post(
          url,
          headers: {
            'Content-Type': 'application/json',
            'X-Goog-Api-Key': _key,
            'X-Goog-FieldMask': fieldMask,
            'X-Android-Package': Env.androidPackage,
            'X-Android-Cert': _cert,
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      var msg = 'HTTP ${res.statusCode}';
      try {
        final m = (jsonDecode(res.body) as Map)['error']?['message'];
        if (m is String && m.isNotEmpty) msg = m;
      } catch (_) {} // non-JSON error body: keep the generic message
      throw GoogleApiException(res.statusCode, msg);
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }
}
